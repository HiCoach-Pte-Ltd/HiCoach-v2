require "test_helper"

# A lesson's place is picked, not only typed (spec, "Lesson places from Google Maps, 8 Dec 2026"):
# new lessons, weekly lessons, group classes and Edit details keep the place that was picked and the
# "Court or meeting point" line; the lesson's screen gets a link to Google Maps; the place box lists
# the coach's last places.
class CoachLessonPlacesApiTest < ActionDispatch::IntegrationTest
  KALLANG = "ChIJkallang01".freeze
  FARRER = "ChIJfarrer02".freeze

  def coach = coach_profiles(:daniel)
  def error_code = response.parsed_body.dig("error", "code")
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def saved(google_place_id) = Places.pick(google_place_id)

  setup do
    @ids_before = [ Lesson, RecurringSeries, GroupClassSeries ].index_with { _1.pluck(:id) }
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  def link_body(**overrides)
    { student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Kallang Tennis Centre", court_booker: "student" }.merge(overrides)
  end

  def create_link(**overrides)
    at_sample_time { post "/api/v1/coach/lesson_links", params: link_body(**overrides), headers: auth(:daniel), as: :json }
  end

  def class_body(**overrides)
    { starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 90, location_name: "Farrer Park Tennis Centre",
      capacity: 2, min_students: 1,
      rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 } ] }.merge(overrides)
  end

  def create_class(**overrides)
    at_sample_time { post "/api/v1/coach/group_classes", params: class_body(**overrides), headers: auth(:daniel), as: :json }
  end

  def edit(lesson, **changes)
    at_sample_time { patch "/api/v1/coach/lessons/#{lesson.id}", params: changes, headers: auth(:daniel), as: :json }
  end

  def details(lesson)
    at_sample_time { get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  # The record the request just made. Not "the last by created_at": fixtures are stamped with the real
  # clock, which can be later than the sample time the request runs at.
  def newest(model) = model.where.not(id: @ids_before.fetch(model)).order(:created_at).last
  def newest_lesson = newest(Lesson)

  test "NUL characters are taken out of the lesson's notes and title before they are saved" do
    lesson = lessons(:chloe_today)
    edit(lesson, title: "Serve\u0000s", note_for_student: "Bring\u0000 water", private_note: "Knee\u0000 strap")
    assert_response :ok
    assert_equal [ "Serves", "Bring water", "Knee strap" ], lesson.reload.values_at(:title, :coach_note_for_student, :coach_private_note)
  end

  test "an older phone's save doesn't replace a note rewritten since: nothing is changed, and it says the note there is" do
    lesson = lessons(:chloe_today)
    lesson.update!(coach_note_for_student: "Bring water", coach_private_note: "Knee strap")
    edit(lesson, title: "Serves", note_for_student: "Bring a hat", private_note: "Gate 4", shown: { note_for_student: "Bring balls", private_note: "Knee strap" })
    assert_response :conflict
    assert_equal({ "code" => "note_changed", "message" => "Nothing was done: you changed this on another phone or computer, after you opened it.",
                   "notes" => { "note_for_student" => "Bring water" } }, response.parsed_body["error"])
    assert_equal [ "Chloe's backhand", "Bring water", "Knee strap" ], lesson.reload.values_at(:title, :coach_note_for_student, :coach_private_note)

    # Seen by now, it is replaced; the same save again, its answer lost, is no change by somebody.
    2.times do
      edit(lesson, note_for_student: "Bring a hat", shown: { note_for_student: "Bring water" })
      assert_response :ok
    end
    edit(lesson, note_for_student: "", shown: { note_for_student: "Bring a hat" })
    edit(lesson, note_for_student: "Balls", shown: { note_for_student: "Bring a hat" })
    assert_equal({ "note_for_student" => nil }, response.parsed_body.dig("error", "notes"))
  end

  test "a title or note sent as a list or an object changes nothing" do
    lesson = lessons(:chloe_today)
    lesson.update!(title: "Serves", coach_note_for_student: "Bring water")
    lesson.update!(location_name: "Bishan ActiveSG", location_detail: "Court 3")
    edit(lesson, title: [ "a" ], note_for_student: { "x" => "a" }, location_detail: [ "a" ])
    assert_response :ok
    assert_equal [ "Serves", "Bring water", "Court 3" ], lesson.reload.values_at(:title, :coach_note_for_student, :location_detail)
  end

  test "while place search is on, a new lesson's place must be picked" do
    with_places do
      assert_no_difference -> { Lesson.count } do
        create_link
        assert_response :unprocessable_entity
        assert_equal [ "place_pick", "Pick the place from the suggestions." ], response.parsed_body["error"].values_at("code", "message")

        create_link(place_id: SecureRandom.uuid)
        assert_equal "place_pick", error_code
        create_link(place_id: "not an id")
        assert_equal "place_pick", error_code
      end
    end
  end

  test "a picked place is kept with the lesson, with its court or meeting point" do
    with_places do
      place = saved(KALLANG)
      create_link(place_id: place.id, location_detail: "  Court 3,   meet at the lobby ")
      assert_response :created
      lesson = newest_lesson
      assert_equal [ "Kallang Tennis Centre", place.id, "Court 3, meet at the lobby" ],
                   [ lesson.location_name, lesson.place_id, lesson.location_detail ]
      assert_equal({ "id" => place.id, "detail" => "Court 3, meet at the lobby",
                     "maps_url" => "https://www.google.com/maps/search/?api=1&query=Kallang+Tennis+Centre&query_place_id=ChIJkallang01" },
                   details(lesson)["place"])
    end
  end

  test "the coach asks what a place does to the distance charge before saving it" do
    lesson = lessons(:chloe_today)
    ask = ->(id, **body) { at_sample_time { post "/api/v1/coach/lessons/#{id}/place_charge", params: body, headers: auth(:daniel), as: :json } }
    with_places do
      place = saved(KALLANG)
      lesson.update!(surcharge_cents: 3000)
      ask.(lesson.id, location_name: "Kallang Tennis Centre", place_id: place.id)
      assert_response :ok
      assert_matches_example "coach_place_charge.json", response.parsed_body
      assert_equal "There is no distance charge any more. It was S$30. When you save, Lisa is told.", response.parsed_body["line"]
      assert_equal 3000, lesson.reload.surcharge_cents
      ask.(lesson.id, location_name: "Somewhere")
      assert_equal "place_pick", error_code
      ask.(SecureRandom.uuid, location_name: "")
      assert_response :not_found
    end
  end

  test "the court or meeting point is up to 60 characters" do
    with_places do
      place = saved(KALLANG)
      create_link(place_id: place.id, location_detail: "x" * 61)
      assert_response :unprocessable_entity
      assert_equal "text_too_long", error_code
      create_link(place_id: place.id, location_detail: "x" * 60)
      assert_response :created
    end
  end

  test "a place left to the student needs no pick" do
    with_places do
      create_link(place_chosen_by: "student", location_name: nil, place_id: saved(KALLANG).id, location_detail: "Court 3")
      assert_response :created
      assert_equal [ nil, nil, nil ], newest_lesson.slice(:location_name, :place_id, :location_detail).values
    end
  end

  test "while place search is off a typed place is taken as before, with no position" do
    create_link(location_name: "Condo court, East Coast", location_detail: "Court 1")
    assert_response :created
    lesson = newest_lesson
    assert_equal [ "Condo court, East Coast", nil, "Court 1" ], [ lesson.location_name, lesson.place_id, lesson.location_detail ]
    assert_equal({ "id" => nil, "detail" => "Court 1", "maps_url" => nil }, details(lesson)["place"])
  end

  test "while Google can't be reached a typed place is taken too, and Google is asked once to see" do
    with_places do |google|
      create_link(location_name: "Condo court, East Coast")
      assert_equal "place_pick", error_code
      assert_equal [ [ "Singapore", nil ] ], google.searches

      google.down = true
      create_link(location_name: "Condo court, East Coast")
      assert_response :created
      assert_equal [ "Condo court, East Coast", nil ], newest_lesson.slice(:location_name, :place_id).values
    end
  end

  test "a weekly lesson and every week of it keep the place" do
    with_places do
      place = saved(KALLANG)
      create_link(starts_at: "2026-12-17T08:00:00+08:00", repeats: true, place_id: place.id, location_detail: "Court 3")
      assert_response :created
      series = newest(RecurringSeries)
      assert_equal [ place.id, "Court 3" ], [ series.place_id, series.location_detail ]
      weeks = series.lessons.to_a
      assert_operator weeks.size, :>, 1
      assert_equal [ [ place.id, "Court 3" ] ], weeks.map { [ _1.place_id, _1.location_detail ] }.uniq
    end
  end

  test "Edit details: new words need a picked place; the same words keep theirs" do
    lesson = lessons(:chloe_today)
    with_places do
      kallang, farrer = saved(KALLANG), saved(FARRER)

      edit(lesson, title: "Chloe's volleys", location_name: "Condo court, East Coast")
      assert_response :ok
      assert_nil lesson.reload.place_id, "a place typed before places were picked stays as it is"

      edit(lesson, location_name: "Kallang Tennis Centre")
      assert_response :unprocessable_entity
      assert_equal "place_pick", error_code
      assert_equal "Condo court, East Coast", lesson.reload.location_name

      edit(lesson, location_name: "Kallang Tennis Centre", place_id: kallang.id, location_detail: "Court 3")
      assert_response :ok
      assert_equal [ "Kallang Tennis Centre", kallang.id, "Court 3" ], lesson.reload.slice(:location_name, :place_id, :location_detail).values

      edit(lesson, location_name: "Kallang Tennis Centre", title: "Serves")
      assert_response :ok
      assert_equal [ kallang.id, "Court 3" ], lesson.reload.slice(:place_id, :location_detail).values

      edit(lesson, location_detail: "Court 5")
      assert_response :ok
      assert_equal [ kallang.id, "Court 5" ], lesson.reload.slice(:place_id, :location_detail).values

      edit(lesson, location_name: "Farrer Park Tennis Centre", place_id: farrer.id)
      assert_response :ok
      assert_equal [ "Farrer Park Tennis Centre", farrer.id, nil ], lesson.reload.slice(:location_name, :place_id, :location_detail).values,
                   "the court belonged to the old place"

      edit(lesson, location_name: "")
      assert_response :ok
      assert_equal [ nil, nil, nil ], lesson.reload.slice(:location_name, :place_id, :location_detail).values
    end
  end

  test "Edit details for all later lessons moves the weekly lesson's place too" do
    lesson = lessons(:chloe_today)
    with_places do
      kallang = saved(KALLANG)
      edit(lesson, scope: "all_later", location_name: "Kallang Tennis Centre", place_id: kallang.id, location_detail: "Court 3")
      assert_response :ok
      assert_equal [ "Kallang Tennis Centre", kallang.id, "Court 3" ],
                   lesson.recurring_series.reload.slice(:location_name, :place_id, :location_detail).values
    end
  end

  test "a group class's place must be picked too, and its weeks keep it" do
    with_places do
      farrer = saved(FARRER)
      create_class
      assert_response :unprocessable_entity
      assert_equal "place_pick", error_code

      create_class(place_id: farrer.id, location_detail: "Court 2")
      assert_response :created
      assert_equal({ "id" => farrer.id, "detail" => "Court 2",
                     "maps_url" => "https://www.google.com/maps/search/?api=1&query=Farrer+Park+Tennis+Centre&query_place_id=ChIJfarrer02" },
                   response.parsed_body.dig("group_class", "place"))

      create_class(starts_at: "2026-12-16T08:00:00+08:00", repeats: true, place_id: farrer.id, location_detail: "Court 2")
      assert_response :created
      series = newest(GroupClassSeries)
      assert_equal [ farrer.id, "Court 2" ], [ series.place_id, series.location_detail ]
      assert_equal [ [ farrer.id, "Court 2" ] ], series.group_classes.map { [ _1.place_id, _1.location_detail ] }.uniq
    end
  end

  test "the place box lists the coach's last places, newest first, each once" do
    with_places do |google|
      kallang, farrer = saved(KALLANG), saved(FARRER)
      travel_to(t("2026-12-10 09:00")) { create_link_now(place_id: kallang.id, starts_at: "2026-12-16T08:00:00+08:00") }
      travel_to(t("2026-12-11 09:00")) { create_class_now(place_id: farrer.id) }
      travel_to(t("2026-12-12 08:00")) do
        create_link_now(place_id: kallang.id, location_name: "Kallang (Court 3 side)", starts_at: "2026-12-16T10:00:00+08:00")
      end

      get "/api/v1/places", headers: auth(:daniel)
      assert_response :ok
      assert_equal [ { "place_id" => kallang.id, "name" => "Kallang (Court 3 side)", "address" => kallang.address },
                     { "place_id" => farrer.id, "name" => "Farrer Park Tennis Centre", "address" => farrer.address } ],
                   response.parsed_body["recent"]
      assert_equal [], response.parsed_body["suggestions"]
      assert_empty google.searches

      get "/api/v1/places", headers: auth(:lisa)
      assert_equal [], response.parsed_body["recent"]

      # Another coach's list has none of Daniel's places.
      assert_equal [], Places::Recent.call(coach_profiles(:mei))
    end
  end

  test "the place box lists 5 places at most" do
    places = (1..6).map { |n| Place.create!(google_place_id: "ChIJcourt0#{n}", address: "#{n} Court Road") }
    places.each_with_index do |place, n|
      create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 08:00") + n.days, ends_at: t("2026-12-16 09:00") + n.days,
                       place: place, location_name: "Court #{n + 1}", created_at: t("2026-12-10 09:00") + n.hours)
    end
    assert_equal [ "Court 6", "Court 5", "Court 4", "Court 3", "Court 2" ], Places::Recent.call(coach).pluck(:name)
  end

  def create_link_now(**overrides)
    post "/api/v1/coach/lesson_links", params: link_body(**overrides), headers: auth(:daniel), as: :json
    assert_response :created
  end

  def create_class_now(**overrides)
    post "/api/v1/coach/group_classes", params: class_body(**overrides), headers: auth(:daniel), as: :json
    assert_response :created
  end
end
