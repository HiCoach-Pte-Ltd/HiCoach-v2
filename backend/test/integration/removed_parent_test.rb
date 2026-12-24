require "test_helper"

# Lisa removes Tom as Chloe's parent as he presses a button about one of Chloe's lessons: his page or screen was found
# for him, and he is removed before his change has the coach's lock. Nothing changes, and he is told why, on
# hicoach.app and in the app. Sat 12 Dec 2026, 8:45 am.
class RemovedParentTest < ActionDispatch::IntegrationTest
  setup do
    travel_to t("2026-12-12 08:45")
    @tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), @tom, now: Time.current)
    MediaStore.current = MediaStore::Fake.new
  end

  teardown { MediaStore.current = MediaStore::Fake.new }

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def daniel = coach_profiles(:daniel)
  def dec_19 = lessons(:chloe_dec_19)
  def times = [ "2026-12-13T09:00:00+08:00" ]
  def told = "You're no longer Chloe's parent on HiCoach. To book for Chloe or change anything of Chloe's, ask another of Chloe's parents for a link."

  def sign_in_tom = post("/auth/password", params: { email: @tom.email, password: "correct-horse", return_to: "/home" })

  def tom_headers
    post "/api/v1/sessions", params: { email: @tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # Tom's own request to move the lesson, Daniel's, a booking and a weekly request that wait for Daniel, and a week
  # Daniel's holiday skips: what each change is about, on the web and in the app.
  def changes
    mine = Reschedules::Ask.new(@tom, dec_19, times: [ t("2026-12-16 07:00") ], now: Time.current).call
    daniels = Reschedules::Propose.new(daniel, lessons(:chloe_jan_2), starts_at: t("2027-01-03 09:00"), now: Time.current).call
    about = { coach_profile: daniel, sport: sports(:tennis), learner: chloe, payer: lisa, status: "waiting_for_coach", rate_cents: 8000 }
    booking = Lesson.create!(**about, created_via: "student_booking", cancellation_window_hours: 24,
                                      starts_at: t("2026-12-16 19:30"), ends_at: t("2026-12-16 20:30"))
    weekly = RecurringSeries.create!(**about, weekday: 3, start_minute: 420, duration_minutes: 60, starts_on: Date.new(2026, 12, 16),
                                              location_name: "Condo court", court_booker: "student")
    week = SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == t("2026-12-26 11:00") }
    [ [ "/home/lessons/#{dec_19.id}/cancel", "lessons/#{dec_19.id}/cancel", { scope: "this_lesson" } ],
      [ "/home/lessons/#{lessons(:chloe_today).id}/move", "lessons/#{lessons(:chloe_today).id}/move", { times: times } ],
      [ "/home/lessons/#{dec_19.id}/requests/#{mine.id}/take_back", "lessons/#{dec_19.id}/requests/#{mine.id}/take_back", {} ],
      [ "/home/lessons/#{lessons(:chloe_jan_2).id}/requests/#{daniels.id}/accept", "lessons/#{lessons(:chloe_jan_2).id}/requests/#{daniels.id}/accept", {} ],
      [ "/home/lessons/#{booking.id}/take_back", "lessons/#{booking.id}/take_back", {} ],
      [ "/home/requests/#{weekly.id}/take_back", "weekly_requests/#{weekly.id}/take_back", {} ],
      [ "/home/weeks/#{week.id}", "skipped_weeks/#{week.id}", { times: times } ] ]
  end

  # Of Chloe's lessons; the notices about Tom joining and leaving are the test's own.
  def state
    [ Lesson.where(learner: chloe), RecurringSeries.where(learner: chloe), RescheduleRequest.all ].map { |things| things.order(:id).pluck(:id, :status) } +
      [ Cancellation.count, Notification.where.not(kind: %w[parent_joined parent_removed]).count ]
  end

  # Lisa removes Tom just before the block's change gets the coach's lock.
  def removed_as_he_presses(&)
    lock = CoachLock.method(:with)
    removed = false
    first = lambda do |coach, &change|
      # Said first: removing him asks for the coach's lock too.
      first_time, removed = !removed, true
      ParentLinks.remove(lisa, chloe, @tom.id) if first_time
      lock.call(coach, &change)
    end
    CoachLock.stub(:with, first, &)
    assert removed, "the change never asked for the coach's lock"
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), @tom, now: Time.current)
  end

  test "on hicoach.app: every change of a lesson of Chloe's is refused on his Home, which says why" do
    all, before = changes, state
    sign_in_tom
    all.each do |path, _, params|
      removed_as_he_presses { post path, params: params }
      assert_redirected_to "/home", path
      follow_redirect!
      assert_select ".web-error", { text: told }, path
      assert_equal before, state, path
    end
  end

  test "in the app: every change of a lesson of Chloe's is refused, saying why" do
    all, before = changes, state
    headers = tom_headers
    all.each do |_, path, params|
      removed_as_he_presses { post "/api/v1/student/#{path}", params: params, headers: headers, as: :json }
      assert_response :conflict, path
      assert_equal({ "code" => "not_parent", "message" => told }, response.parsed_body["error"], path)
      assert_equal before, state, path
    end
  end

  # What he can say about a lesson or class that has begun or is over: [ when, what is there already, the page's path,
  # the app's, what is sent, how ].
  def words
    dec_12, place = lessons(:chloe_today), chloes_place
    report = ->(about) { NoShows::Report.new(lisa, about, now: Time.current).call }
    answered = -> { report.(place) && NoShows::Answer.new(place, agree: false, now: Time.current, by: daniel.user).call && travel_to(t("2026-12-12 17:10")) }
    wrote = -> { Disagreements::Write.new(dec_12.reload, user: lisa, side: "student", text: "Daniel left early.", now: Time.current).call }
    home, app, group = "/home/lessons/#{dec_12.id}", "lessons/#{dec_12.id}", "group_classes/#{place.group_class_id}"
    file = -> { { file_ids: [ toms_photo(dec_12) ] } }
    [ [ "11:12", nil, "#{home}/no-show", "#{app}/no_show" ],
      [ "11:12", -> { report.(dec_12) }, "#{home}/no-show/take_back", "#{app}/no_show/take_back" ],
      [ "16:12", nil, "/home/classes/#{place.id}/no-show", "#{group}/no_show", { learner_id: chloe.id } ],
      [ "16:12", -> { report.(place) }, "/home/classes/#{place.id}/no-show/take_back", "#{group}/no_show/take_back", { learner_id: chloe.id } ],
      [ "10:00", nil, "#{home}/weather", "#{app}/weather" ],
      [ "15:00", nil, "/home/classes/#{place.id}/weather", "#{group}/weather", { learner_id: chloe.id } ],
      [ "12:30", nil, "#{home}/disagree", "#{app}/disagreement", { text: "Daniel left early." } ],
      [ "16:20", answered, "/home/classes/#{place.id}/disagree", "#{group}/disagreements/#{place.id}", { text: "Daniel left early." } ],
      [ "12:30", wrote, "#{home}/disagree/files", "#{app}/disagreement/files", file, :put ] ]
  end

  def chloes_place
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-12T16:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2, min_students: 1,
               rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(group_class, lisa, now: Time.current, child_names: [ "Chloe" ]).call
    group_class.places.sole
  end

  def toms_photo(lesson)
    started = Disagreements::Files.new(lesson, user: @tom, side: "student", now: Time.current).start!(name: "court.jpg", content_type: "image/jpeg", byte_size: 2_000)
    MediaStore.current.put(DisagreementFile.find(started[:id]).key, byte_size: 2_000, content_type: "image/jpeg")
    started[:id]
  end

  def said = [ NoShowReport, StudentWeatherReport, Disagreement ].map { _1.order(:id).map(&:attributes) } + [ DisagreementFile.where.not(attached_at: nil).count, state ]

  # Each in a world of its own, as one leaves no room for the next: what was read in the last one is read again.
  def each_word
    words.each do |clock, first, web, app, params, how|
      ApplicationRecord.transaction(requires_new: true) do
        [ @tom, lisa, chloe ].each(&:reload)
        travel_to t("2026-12-12 #{clock}")
        first&.call
        params = params.call if params.respond_to?(:call)
        before = said
        yield web, app, params || {}, how || :post
        assert_equal before, said, web
        raise ActiveRecord::Rollback
      end
    end
  end

  test "on hicoach.app: a report, taking one back and his side of a disagreement are refused the same way" do
    sign_in_tom
    each_word do |path, _, params, how|
      removed_as_he_presses { public_send(how, path, params: params) }
      assert_redirected_to "/home", path
      assert_equal told, flash[:error], path
    end
  end

  test "in the app: a report, taking one back and his side of a disagreement are refused the same way" do
    headers = tom_headers
    each_word do |_, path, params, how|
      removed_as_he_presses { public_send(how, "/api/v1/student/#{path}", params: params, headers: headers, as: :json) }
      assert_response :conflict, path
      assert_equal({ "code" => "not_parent", "message" => told }, response.parsed_body["error"], path)
    end
  end
end
