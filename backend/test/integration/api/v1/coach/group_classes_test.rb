require "test_helper"

# The coach's group class endpoints (spec, "Group classes", answers of 8 Dec 2026), end to end.
class CoachGroupClassesApiTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def error_code = response.parsed_body.dig("error", "code")
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  # A 90-minute class on Wed 16 Dec for up to 4, needing 2: S$100 for one, S$60 each for two, S$50
  # each for three, S$55 each for four.
  def class_body(**overrides)
    { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
      capacity: 4, min_students: 2, title: "Beginners' clinic", description: "Grips, rallying and serving.",
      prerequisite: "Bring a racket.",
      rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 },
               { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
  end

  def create_class(**overrides)
    at_sample_time { post "/api/v1/coach/group_classes", params: class_body(**overrides), headers: auth(:daniel), as: :json }
  end

  def edit_words(id, at: t("2026-12-12 08:45"), as: :daniel, **words)
    travel_to(at) { patch "/api/v1/coach/group_classes/#{id}/words", params: words, headers: auth(as), as: :json }
  end

  test "creating a class answers 201 with its details, each size's price and what to share" do
    create_class
    assert_response :created
    assert_matches_example "coach_group_class.json", response.parsed_body
    body = response.parsed_body["group_class"]
    assert_equal [ "Beginners' clinic", "Tennis", "2026-12-16T08:00:00+08:00", "2026-12-16T09:30:00+08:00", "open" ],
                 body.values_at("title", "sport_name", "starts_at", "ends_at", "status")
    assert_equal [ 4, 2, 0, "0 of 4 joined" ], body.values_at("capacity", "min_students", "joined", "joined_line")
    assert_equal [ "Other students can still book this time until the first student joins.",
                   "Needs at least 2 students. If fewer have joined by 8 pm the night before, the class is cancelled and nobody is charged." ],
                 body["lines"]
    assert_equal [ [ "2 students", "S$60", "S$90" ], [ "3 students", "S$50", "S$75" ], [ "4 students", "S$55", "S$82.50" ] ],
                 body["rates"].map { _1.values_at("label", "hourly_rate", "price") }
    assert_equal [ [ 2, 6000, 9000 ], [ 3, 5000, 7500 ], [ 4, 5500, 8250 ] ],
                 body["rates"].map { _1.values_at("students", "hourly_rate_cents", "price_cents") }

    link = body["link"]
    assert_match %r{\Ahttps://hicoach\.app/g/[0-9A-Z]{5}-[0-9A-Z]{5}\z}, link["url"]
    assert_equal "Beginners' clinic with Daniel Reyes", link["heading"]
    assert_equal "Hi, I'm running a group class, Beginners' clinic: Wed 16 Dec, 8:00 am at Kallang Tennis Centre, " \
                 "for up to 4 students. See the details and join here: #{link['shown']}", link["message"]

    group_class = GroupClass.find(body["id"])
    assert_equal({ "1" => 10_000, "2" => 6000, "3" => 5000, "4" => 5500 }, group_class.rates)
    assert_equal group_class, GroupClass.find_by_code(link["code"].downcase)
  end

  test "a class is for people with the link until the coach lets anyone find it, every week of a weekly one" do
    create_class(listed: true)
    assert_equal true, response.parsed_body.dig("group_class", "listed")
    create_class(repeats: true, starts_at: "2026-12-17T08:00:00+08:00")
    body = response.parsed_body["group_class"]
    assert_equal false, body["listed"]

    later = GroupClass.find(body["id"]).group_class_series.group_classes.order(:starts_at).last
    at_sample_time { patch "/api/v1/coach/group_classes/#{later.id}", params: { listed: true }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_matches_example "coach_group_class.json", response.parsed_body
    at_sample_time { get "/api/v1/coach/group_classes/#{body['id']}", headers: auth(:daniel) }
    assert_equal true, response.parsed_body.dig("group_class", "listed")

    at_sample_time { patch "/api/v1/coach/group_classes/#{later.id}", params: { listed: "maybe" }, headers: auth(:daniel), as: :json }
    assert_response :bad_request
    at_sample_time { patch "/api/v1/coach/group_classes/#{later.id}", params: { listed: false }, headers: auth(:other_coach), as: :json }
    assert_response :not_found
    travel_to(later.starts_at + 1.minute) { patch "/api/v1/coach/group_classes/#{later.id}", params: { listed: false }, headers: auth(:daniel), as: :json }
    assert_equal "class_started", error_code
  end

  test "the coach plans another price for a weekly class, and the class says so" do
    create_class(repeats: true)
    id = response.parsed_body.dig("group_class", "id")
    terms = response.parsed_body.dig("group_class", "change_terms")
    assert_equal [ "Kallang Tennis Centre", nil, "2026-12-27", nil ], terms.values_at("location_name", "starts_on", "earliest_on", "line")
    change = ->(as: :daniel, **body) { at_sample_time { patch "/api/v1/coach/group_classes/#{id}/terms", params: body, headers: auth(as), as: :json } }

    change.call(rates: [ 2, 3, 4 ].map { { students: _1, hourly_rate_cents: 8000 } })
    assert_response :ok
    terms = response.parsed_body.dig("group_class", "change_terms")
    assert_equal [ "2026-12-30", [ 8000 ] * 3 ], [ terms["starts_on"], terms["rates"].pluck("hourly_rate_cents") ]
    assert_match(/\AFrom Wed 30 Dec each student pays S\$120\./, terms["line"])
    assert_includes response.parsed_body.dig("group_class", "lines"), terms["line"]

    change.call(rates: [ { students: 2, hourly_rate_cents: 8000 } ])
    assert_equal [ 422, "class_rates" ], [ response.status, error_code ]
    change.call(as: :other_coach, location_name: "Bishan")
    assert_response :not_found
  end

  test "the coach changes a class's title and description until it is over, and nobody is told" do
    create_class
    id = response.parsed_body.dig("group_class", "id")
    before = GroupClass.find(id)
    before.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")

    assert_no_difference -> { Notification.count } do
      edit_words(id, title: " Serve clinic ", description: "")
    end
    assert_response :ok
    body = response.parsed_body["group_class"]
    assert_equal [ "Serve clinic", nil, "Bring a racket." ], body.values_at("title", "description", "prerequisite")
    assert_equal [ { "scope" => "this_class", "label" => "This class" } ], body["edit_choices"]
    assert_equal before.attributes.except("title", "description", "updated_at"), before.reload.attributes.except("title", "description", "updated_at")

    edit_words(id, title: nil)
    assert_equal "Tennis group class", response.parsed_body.dig("group_class", "title")
    edit_words(id, title: "a" * 61)
    assert_equal [ 422, "class_text" ], [ response.status, error_code ]
    edit_words(id, description: "a" * 601)
    assert_equal "class_text", error_code
    edit_words(id, scope: "all_later", title: "Every week")
    assert_equal [ 422, "class_scope" ], [ response.status, error_code ]
    edit_words(id, as: :other_coach, title: "Mine")
    assert_response :not_found

    edit_words(id, at: before.ends_at - 1.minute, title: "Still on")
    assert_response :ok
    edit_words(id, at: before.ends_at, title: "Over")
    assert_equal [ 409, "class_over" ], [ response.status, error_code ]
    travel_to(before.ends_at) { get "/api/v1/coach/group_classes/#{id}", headers: auth(:daniel) }
    assert_equal [ "Still on", [] ], response.parsed_body["group_class"].values_at("title", "edit_choices")
  end

  test "a weekly class's new title is for that week, or for it and every later week, those not made yet included" do
    create_class(repeats: true, starts_at: "2026-12-17T08:00:00+08:00")
    series = GroupClass.find(response.parsed_body.dig("group_class", "id")).group_class_series
    titles = -> { series.group_classes.order(:starts_at).pluck(:title) }
    _, second, third = series.group_classes.order(:starts_at).to_a
    old = "Beginners' clinic"
    assert_equal [ old ] * 3, titles.call

    edit_words(third.id, title: "Christmas special")
    assert_equal [ "Just this class (Thu 7 Jan)", "This and all future classes" ],
                 response.parsed_body.dig("group_class", "edit_choices").pluck("label")
    assert_equal [ [ old, old, "Christmas special" ], old ], [ titles.call, series.reload.title ]

    edit_words(second.id, scope: "all_later", title: "Serve clinic")
    assert_response :ok
    assert_equal [ old, "Serve clinic", "Serve clinic" ], titles.call
    GroupClasses::ExtendWeekly.new(series.reload, now: t("2026-12-20 09:00")).call
    made = series.group_classes.order(:starts_at).last
    assert_equal [ "2027-01-14", "Serve clinic", "Grips, rallying and serving." ], [ made.starts_at.in_time_zone.to_date.iso8601, made.title, made.description ]

    series.reload.update!(status: "cancelled")
    edit_words(second.id, scope: "all_later", title: "Late")
    assert_equal "class_scope", error_code
  end

  test "the coach hides a class from their own students" do
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    create_class
    path = "/api/v1/coach/group_classes/#{response.parsed_body.dig('group_class', 'id')}/hiding"
    at_sample_time { get path, headers: auth(:daniel) }
    assert_matches_example "coach_group_class_hiding.json", response.parsed_body
    assert_equal [ [ learners(:chloe).id, "Chloe", "9 this year", "Lisa Moh", false, nil ] ],
                 response.parsed_body["students"].map { _1.values_at("learner_id", "learner_name", "learner_age", "payer_name", "hidden", "why_not") }

    at_sample_time { put path, params: { learner_ids: [ learners(:chloe).id ] }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_equal [ "Chloe" ], response.parsed_body.dig("group_class", "hidden_from")
    at_sample_time { put path, params: { learner_ids: [ learners(:alex).id ] }, headers: auth(:daniel), as: :json }
    assert_equal "class_hide_student", error_code
    at_sample_time { put path, headers: auth(:daniel), as: :json }
    assert_response :bad_request
    at_sample_time { get path, headers: auth(:other_coach) }
    assert_response :not_found
  end

  test "a student hidden on another phone stays hidden when an older screen changes someone else" do
    [ :chloe, :alex ].each do |who|
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(who), joined_on: Date.new(2026, 9, 1))
    end
    create_class
    path = "/api/v1/coach/group_classes/#{response.parsed_body.dig('group_class', 'id')}/hiding"
    chloe, alex = learners(:chloe).id, learners(:alex).id
    names = -> { response.parsed_body.dig("group_class", "hidden_from") }
    at_sample_time do
      put path, params: { learner_ids: [ chloe ] }, headers: auth(:daniel), as: :json
      put path, params: { learner_ids: [ alex ], changed: [ alex ] }, headers: auth(:daniel), as: :json
      assert_equal [ learners(:alex).name, "Chloe" ].sort, names.call
      put path, params: { learner_ids: [], changed: [ chloe ] }, headers: auth(:daniel), as: :json
      assert_equal [ learners(:alex).name ], names.call
    end
  end

  test "Add to calendar: the class's calendar file opens without signing in, until the class is cancelled" do
    create_class
    body = response.parsed_body["group_class"]
    file = URI(body["calendar_file_url"])
    assert_equal "/calendar/class", file.path
    at_sample_time { get "#{file.path}?#{file.query}" }
    assert_response :ok
    assert_equal "text/calendar", response.media_type
    assert_includes response.body, "SUMMARY:[HiCoach] Beginners' clinic"
    assert_includes response.headers["Content-Disposition"], "hicoach-class.ics"

    GroupClass.find(body["id"]).update!(status: "cancelled")
    at_sample_time { get "#{file.path}?#{file.query}" }
    assert_response :not_found
    at_sample_time { get "/api/v1/coach/group_classes/#{body['id']}", headers: auth(:daniel) }
    assert_nil response.parsed_body.dig("group_class", "calendar_file_url")
  end

  test "a weekly class answers its first week, says it repeats, and shares one link for every week" do
    create_class(repeats: true)
    assert_response :created
    assert_matches_example "coach_group_class.json", response.parsed_body
    body = response.parsed_body["group_class"]
    assert_equal [ "2026-12-16T08:00:00+08:00", "Every Wednesday", 0 ], body.values_at("starts_at", "repeats_line", "joined")
    assert_equal [ "This time is held for the class every week, so nobody else can book it.",
                   "Needs at least 2 students each week. A week with fewer by 8 pm the night before is cancelled, and nobody is charged for it." ],
                 body["lines"]
    link = body["link"]
    assert_equal "Hi, I'm running a weekly group class, Beginners' clinic: every Wednesday, 8:00 am at Kallang Tennis Centre, " \
                 "for up to 4 students. See the details and join here: #{link['shown']}", link["message"]

    series = GroupClassSeries.find_by_code(link["code"])
    assert_equal 4, series.group_classes.count
    assert_equal body["id"], series.group_classes.order(:starts_at).first.id

    at_sample_time { get "/api/v1/coach/group_classes", headers: auth(:daniel) }
    assert_equal 4, response.parsed_body["group_classes"].size
    assert_equal [ link["code"] ], response.parsed_body["group_classes"].map { _1.dig("link", "code") }.uniq
  end

  test "classes at the same moment keep one order, however they are stored" do
    create_class
    first = GroupClass.find(response.parsed_body.dig("group_class", "id"))
    ids = [ "ffffffff-ffff-4fff-8fff-ffffffffffff", "00000000-0000-4000-8000-000000000000" ]
    ids.each_with_index { |id, n| first.dup.tap { _1.assign_attributes(id: id, code: "same#{n}") }.save!(validate: false) }
    at_sample_time { get "/api/v1/coach/group_classes", headers: auth(:daniel) }
    assert_equal [ ids.last, first.id, ids.first ], response.parsed_body["group_classes"].pluck("id")
  end

  test "a weekly class can end on a date on or after its first class; a one-off class has no end date" do
    create_class(repeats: true, ends_on: "2026-12-30")
    assert_response :created
    assert_equal "Every Wednesday until Wed 30 Dec 2026", response.parsed_body.dig("group_class", "repeats_line")
    assert_equal 3, GroupClassSeries.sole.group_classes.count

    [ "2026-12-16", "next year" ].each do |ends_on|
      create_class(repeats: true, ends_on: ends_on, starts_at: "2026-12-17T08:00:00+08:00")
      assert_response :unprocessable_entity
      assert_equal "class_ends_on", error_code
    end

    create_class(ends_on: "2026-12-16", starts_at: "2026-12-17T08:00:00+08:00")
    assert_response :created
    assert_nil response.parsed_body.dig("group_class", "repeats_line")
    assert_equal 1, GroupClassSeries.count
  end

  test "checking a weekly class says which of its first weeks is skipped" do
    create_confirmed(learner: :marcus, starts_at: t("2026-12-23 09:00"), ends_at: t("2026-12-23 10:00"))
    weekly = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, repeats: true }
    at_sample_time { get "/api/v1/coach/group_classes/check", params: weekly, headers: auth(:daniel) }
    assert_response :ok
    assert_equal({ "refusal" => nil, "warnings" => [ "Wed 23 Dec is taken, so that week is skipped." ], "ends_on" => nil, "shown" => t("2026-12-23 08:00").to_i.to_s, "too_few_check" => "8 pm the night before" },
                 response.parsed_body)

    at_sample_time { get "/api/v1/coach/group_classes/check", params: weekly.merge(ends_on: "2026-12-16"), headers: auth(:daniel) }
    assert_equal({ "refusal" => nil, "warnings" => [], "ends_on" => nil, "shown" => "", "too_few_check" => "8 pm the night before" }, response.parsed_body)

    at_sample_time { get "/api/v1/coach/group_classes/check", params: weekly.merge(ends_on: "2026-12-01"), headers: auth(:daniel) }
    assert_response :unprocessable_entity
    assert_equal "class_ends_on", error_code
  end

  test "checking a weekly class says whose requests it would decline; a one-off class declines none" do
    create_request(learner: :marcus, starts_at: t("2026-12-23 08:00"), ends_at: t("2026-12-23 09:00"))
    weekly = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, repeats: true }
    at_sample_time { get "/api/v1/coach/group_classes/check", params: weekly, headers: auth(:daniel) }
    assert_equal [ "Marcus Tan asked for a time this class takes. Creating the class declines that request and says the time is taken." ],
                 response.parsed_body["warnings"]

    create_request(learner: :priya, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
    at_sample_time { get "/api/v1/coach/group_classes/check", params: weekly, headers: auth(:daniel) }
    assert_match(/ and .* asked for .* declines those requests/, response.parsed_body["warnings"].sole)

    at_sample_time { get "/api/v1/coach/group_classes/check", params: weekly.merge(repeats: false), headers: auth(:daniel) }
    assert_empty response.parsed_body["warnings"]
  end

  test "left unsaid: the title is the sport's, one student is enough, and the class takes the largest size with a rate" do
    create_class(title: nil, min_students: nil, capacity: nil,
                 rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 }, { students: 3, hourly_rate_cents: 4500 } ])
    assert_response :created
    body = response.parsed_body["group_class"]
    assert_equal [ "Tennis group class", 1, 3 ], body.values_at("title", "min_students", "capacity")
    assert_equal [ "Other students can still book this time until the first student joins." ], body["lines"]
    assert_equal [ "1 student", "2 students", "3 students" ], body["rates"].pluck("label")
    assert body.dig("link", "message").start_with?("Hi, I'm running a tennis group class: Wed 16 Dec, 8:00 am at Kallang Tennis Centre")
  end

  test "the class's details and the list of classes show it, and count who has joined" do
    create_class
    id = response.parsed_body.dig("group_class", "id")
    GroupClassPlace.create!(group_class_id: id, learner: learners(:chloe), payer: users(:lisa))

    at_sample_time { get "/api/v1/coach/group_classes/#{id}", headers: auth(:daniel) }
    assert_response :ok
    body = response.parsed_body["group_class"]
    assert_equal [ 1, "1 of 4 joined" ], body.values_at("joined", "joined_line")
    assert_equal 1, body["lines"].size

    at_sample_time { get "/api/v1/coach/group_classes", headers: auth(:daniel) }
    assert_response :ok
    assert_equal [ id ], response.parsed_body["group_classes"].pluck("id")

    travel_to(t("2026-12-16 09:30")) { get "/api/v1/coach/group_classes", headers: auth(:daniel) }
    assert_equal [], response.parsed_body["group_classes"]
  end

  test "cancelling with a note that has a NUL character or isn't text is not a server error" do
    [ "Court\u0000 closed", [ "a" ], { "a" => 1 } ].each do |note|
      create_class
      id = response.parsed_body.dig("group_class", "id")
      GroupClasses::Join.new(GroupClass.find(id), users(:marcus), now: t("2026-12-12 08:45"), myself: true).call
      at_sample_time do
        post "/api/v1/coach/group_classes/#{id}/cancel", params: { reason: "other", detail: "unwell", note: note }, headers: auth(:daniel), as: :json
      end
      assert_response :ok, note.inspect
      assert_not_includes GroupClass.find(id).attributes.values.join, "\u0000"
    end
  end

  test "the details name who is in the class, and cancelling it tells them and answers it cancelled" do
    create_class
    id = response.parsed_body.dig("group_class", "id")
    GroupClasses::Join.new(GroupClass.find(id), users(:marcus), now: t("2026-12-12 08:45"), myself: true).call

    at_sample_time { get "/api/v1/coach/group_classes/#{id}", headers: auth(:daniel) }
    body = response.parsed_body["group_class"]
    whys = [ { "detail" => "unwell", "label" => "Sick" }, { "detail" => "family_emergency", "label" => "Family emergency" },
             { "detail" => "cant_make_it", "label" => "No longer able to make it" } ]
    assert_equal [ [ { "learner_name" => "Marcus Tan", "learner_age" => nil, "payer_name" => nil, "pays_monthly" => false, "unpaid_line" => nil, "dispute_line" => nil } ], true,
                   [ { "scope" => "this_class", "label" => "Cancel this class",
                       "reasons" => [ { "reason" => "other", "label" => "I'm not able to make it", "penalty_line" => nil, "details" => whys, "shown" => "1-0" } ] } ],
                   "Its student is told, and nobody is charged.", nil ],
                 body.values_at("students", "can_cancel", "cancel_choices", "cancel_line", "cancelled_line")

    at_sample_time { post "/api/v1/coach/group_classes/#{id}/cancel", params: { scope: "all_later" }, headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "class_scope", error_code
    at_sample_time { post "/api/v1/coach/group_classes/#{id}/cancel", headers: auth(:other_coach), as: :json }
    assert_response :not_found
    at_sample_time { post "/api/v1/coach/group_classes/#{id}/cancel", headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "invalid_reason", error_code
    at_sample_time { post "/api/v1/coach/group_classes/#{id}/cancel", params: { reason: "other", detail: "bored" }, headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "invalid_reason", error_code

    at_sample_time do
      post "/api/v1/coach/group_classes/#{id}/cancel", params: { reason: "other", detail: "unwell" }, headers: auth(:daniel), as: :json
    end
    assert_response :ok
    assert_equal [ [ "Marcus Tan" ], 0, "Class cancelled. Marcus Tan has been told." ], response.parsed_body.values_at("told_names", "points", "said")
    assert_equal [ "cancelled", false, [],
                   "You cancelled this class. Its student was told, and nobody was charged. Your reason: Sick." ],
                 response.parsed_body["group_class"].values_at("status", "can_cancel", "cancel_choices", "cancelled_line")
    at_sample_time { assert_same_when_sent_again }
    at_sample_time { get "/api/v1/coach/group_classes", headers: auth(:daniel) }
    assert_equal [], response.parsed_body["group_classes"]

    at_sample_time { post "/api/v1/coach/group_classes/#{id}/cancel", headers: auth(:daniel), as: :json }
    assert_response :conflict
    assert_equal "class_started", error_code
  end

  test "a weekly class can be cancelled for one week, or for this and all later weeks" do
    create_class(repeats: true)
    body = response.parsed_body["group_class"]
    assert_equal [ { "scope" => "this_class", "label" => "Just this class (Wed 16 Dec)", "reasons" => [] },
                   { "scope" => "all_later", "label" => "This and all future classes", "reasons" => [] } ], body["cancel_choices"]

    at_sample_time { post "/api/v1/coach/group_classes/#{body['id']}/cancel", params: { scope: "all_later" }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_equal "This class and all future ones are cancelled.", response.parsed_body["said"]
    assert_equal "cancelled", GroupClassSeries.sole.status
    assert_equal [ "cancelled" ], GroupClass.distinct.pluck(:status)
    at_sample_time { assert_same_when_sent_again }
  end

  test "another coach's class, or an id that is no class, is not found" do
    create_class
    id = response.parsed_body.dig("group_class", "id")
    at_sample_time { get "/api/v1/coach/group_classes/#{id}", headers: auth(:other_coach) }
    assert_response :not_found
    at_sample_time { get "/api/v1/coach/group_classes/#{SecureRandom.uuid}", headers: auth(:daniel) }
    assert_response :not_found
  end

  test "a new class starts with the sport's rate for one student, then with the last class's rates and size" do
    at_sample_time { get "/api/v1/coach/group_classes/defaults", headers: auth(:daniel) }
    assert_response :ok
    assert_equal({ "sport_id" => sports(:tennis).id, "capacity" => nil, "min_students" => 1,
                   "rates" => [ { "students" => 1, "hourly_rate_cents" => 8000 } ] }, response.parsed_body)

    create_class
    at_sample_time { get "/api/v1/coach/group_classes/defaults", params: { sport_id: sports(:tennis).id }, headers: auth(:daniel) }
    assert_response :ok
    body = response.parsed_body
    assert_equal [ 4, 2 ], body.values_at("capacity", "min_students")
    assert_equal [ [ 1, 10_000 ], [ 2, 6000 ], [ 3, 5000 ], [ 4, 5500 ] ], body["rates"].map { _1.values_at("students", "hourly_rate_cents") }

    at_sample_time { get "/api/v1/coach/group_classes/defaults", params: { sport_id: SecureRandom.uuid }, headers: auth(:daniel) }
    assert_response :unprocessable_entity
    assert_equal "link_sport", error_code
  end

  def put_usual_rates(rates, id: daniel_tennis.id, as: :daniel)
    put "/api/v1/coach/sports/#{id}/class_rates", params: { rates: rates }, headers: auth(as), as: :json
  end

  def daniel_tennis = coach_profiles(:daniel).coach_sports.find_by!(sport: sports(:tennis))

  def defaults
    at_sample_time { get "/api/v1/coach/group_classes/defaults", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body.slice("capacity", "min_students").merge(
      "rates" => response.parsed_body["rates"].map { _1.values_at("students", "hourly_rate_cents") }
    )
  end

  test "a new class starts with the usual rates from Settings, before the last class's" do
    create_class
    put_usual_rates [ { students: 2, hourly_rate_cents: 6500 }, { students: 3, hourly_rate_cents: 5500 } ]
    assert_response :ok
    assert_equal [ [ 2, 6500 ], [ 3, 5500 ] ],
                 response.parsed_body["sports"].sole["class_rates"].map { _1.values_at("students", "hourly_rate_cents") }
    assert_equal({ "capacity" => 3, "min_students" => 2, "rates" => [ [ 1, 8000 ], [ 2, 6500 ], [ 3, 5500 ] ] }, defaults)

    # One student pays the hourly rate, whatever it is now.
    daniel_tennis.update!(hourly_rate_cents: 9000)
    assert_equal [ 1, 9000 ], defaults["rates"].first
    # The class already made keeps its own rates.
    assert_equal({ "1" => 10_000, "2" => 6000, "3" => 5000, "4" => 5500 }, GroupClass.sole.rates)

    # "Needs at least" never passes the most the usual rates take.
    GroupClass.sole.update!(min_students: 4)
    assert_equal [ 3, 3 ], defaults.values_at("capacity", "min_students")

    # None again: back to the last class.
    put_usual_rates []
    assert_response :ok
    assert_empty response.parsed_body["sports"].sole["class_rates"]
    assert_equal [ 4, [ 2, 6000 ] ], [ defaults["capacity"], defaults["rates"].second ]
  end

  test "an older screen saves only the usual rates changed on it" do
    row = ->(size, cents) { { students: size, hourly_rate_cents: cents } }
    # what is saved now (cents from 2 students up), what the older screen shows once changed, the sizes changed on it, and what is saved then
    [
      [ [ 7000, 5000 ], [ 6000, 4500 ], [ 3 ], [ 7000, 4500 ] ],                   # the other size was changed elsewhere
      [ [ 6000, 5000, 4000 ], [ 6500, 5000 ], [ 2 ], [ 6500, 5000, 4000 ] ],       # a larger class was added elsewhere
      [ [ 7000, 5000, 4000 ], [ 6000 ], [ 3, 4 ], [ 7000 ] ],                      # larger classes are taken away here
      [ [ 7000 ], [ 6000, 5000, 4500 ], [ 4 ], [ 7000, 5000, 4500 ] ],             # they were taken away elsewhere: no size is missed
      [ [], [ 6000, 4500 ], [ 3 ], [ 6000, 4500 ] ],                               # all were removed elsewhere
      [ [ 7000, 5000 ], [ 6000, 5000 ], [], [ 7000, 5000 ] ]                       # nothing was changed
    ].each do |saved, shown, changed, after|
      put_usual_rates(saved.each_with_index.map { |cents, i| row.(i + 2, cents) })
      put "/api/v1/coach/sports/#{daniel_tennis.id}/class_rates",
          params: { rates: shown.each_with_index.map { |cents, i| row.(i + 2, cents) }, changed: changed }, headers: auth(:daniel), as: :json
      assert_response :ok
      assert_equal after.each_with_index.map { |cents, i| [ i + 2, cents ] },
                   response.parsed_body["sports"].sole["class_rates"].map { _1.values_at("students", "hourly_rate_cents") }, changed.inspect
    end
  end

  test "usual rates run from 2 students up with no size missed, each within the limits" do
    [ nil,
      [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 6000 } ],
      [ { students: 3, hourly_rate_cents: 5000 } ],
      [ { students: 2, hourly_rate_cents: 6000 }, { students: 4, hourly_rate_cents: 5000 } ],
      [ { students: 2, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ],
      [ { students: 2, hourly_rate_cents: 103 } ],
      [ { students: 2, hourly_rate_cents: 100_001 } ],
      (2..31).map { { students: _1, hourly_rate_cents: 5000 } } ].each do |rates|
      put_usual_rates rates
      assert_equal [ 422, "usual_class_rates" ], [ response.status, error_code ], rates.inspect
    end
    assert_empty daniel_tennis.class_rates

    put_usual_rates((2..30).map { { students: _1, hourly_rate_cents: 5000 } })
    assert_response :ok
    assert_equal 30, defaults["capacity"]
  end

  test "usual rates wait for the sport's hourly rate, and are only for the coach's own sports" do
    daniel_tennis.update!(hourly_rate_cents: nil)
    put_usual_rates [ { students: 2, hourly_rate_cents: 6000 } ]
    assert_equal [ 409, "rate_needed" ], [ response.status, error_code ]

    put_usual_rates [ { students: 2, hourly_rate_cents: 6000 } ], as: :new_coach
    assert_equal [ 404, "not_found" ], [ response.status, error_code ]
  end

  test "checking a time says when a class made now is checked for too few students, or that it is too late for that" do
    check = lambda do |starts_at|
      get "/api/v1/coach/group_classes/check", params: { starts_at: starts_at, duration_minutes: 60 }, headers: auth(:daniel)
      response.parsed_body["too_few_check"]
    end
    travel_to(t("2026-12-15 20:30")) do
      assert_nil check.("2026-12-16T13:00:00+08:00")
      assert_equal "8 pm the night before", check.("2026-12-17T13:00:00+08:00")
      coach_profiles(:daniel).update!(cancellation_window_hours: 2)
      assert_equal "2 hours before it starts", check.("2026-12-16T13:00:00+08:00")
    end
  end

  test "checking a time answers what stops it and what only warns" do
    at_sample_time do
      get "/api/v1/coach/group_classes/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90 }, headers: auth(:daniel)
    end
    assert_response :ok
    assert_equal({ "refusal" => nil, "warnings" => [], "ends_on" => nil, "shown" => "", "too_few_check" => "8 pm the night before" }, response.parsed_body)

    at_sample_time do
      get "/api/v1/coach/group_classes/check", params: { starts_at: "2026-12-16T13:00:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
    end
    assert_equal [ "Outside your weekly hours." ], response.parsed_body["warnings"]

    at_sample_time do
      get "/api/v1/coach/group_classes/check", params: { starts_at: lessons(:chloe_today).starts_at.iso8601, duration_minutes: 60 },
                                               headers: auth(:daniel)
    end
    assert_response :ok
    assert_equal "time_taken", response.parsed_body.dig("refusal", "code")

    at_sample_time do
      get "/api/v1/coach/group_classes/check", params: { starts_at: "2026-12-16T08:15:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
    end
    assert_response :unprocessable_entity
    assert_equal "link_time", error_code
  end

  test "a class for a time a confirmed lesson takes is refused with 409, and nothing is made" do
    create_class(starts_at: lessons(:chloe_today).starts_at.iso8601, duration_minutes: 60)
    assert_response :conflict
    assert_equal "time_taken", error_code
    assert_equal 0, GroupClass.count
  end

  test "what isn't allowed is refused with 422 and the sentence to show" do
    { { location_name: " " } => "class_place",
      { capacity: 1 } => "class_capacity",
      { capacity: 31 } => "class_capacity",
      { min_students: 5 } => "class_minimum",
      { capacity: 5 } => "class_rates",
      { min_students: 0 } => "class_minimum",
      { rates: [] } => "class_rates",
      { rates: nil } => "class_rates",
      { rates: [ { students: 3, hourly_rate_cents: 5000 } ] } => "class_rates",
      { rates: [ { students: 2, hourly_rate_cents: 103 } ] } => "class_rates",
      { rates: [ { students: 2, hourly_rate_cents: 100_001 } ] } => "class_rates",
      { rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ] } => "class_rates",
      { rates: [ { students: 31, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ] } => "class_rates",
      { description: "a" * 601 } => "class_text",
      { title: "a" * 61 } => "class_text",
      { duration_minutes: 45 } => "link_length",
      { starts_at: "2026-12-12T08:00:00+08:00" } => "link_time" }.each do |change, code|
      create_class(**change)
      assert_response :unprocessable_entity, "#{change.inspect} should be refused"
      assert_equal [ code, Copy.refusal(code) ], [ error_code, response.parsed_body.dig("error", "message") ], change.inspect
    end
    assert_equal 0, GroupClass.count
  end

  test "a rate for a bigger class than this one takes is kept and not shown" do
    create_class(capacity: 3, rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                                       { students: 5, hourly_rate_cents: 4000 } ])
    assert_response :created
    assert_equal [ "2 students", "3 students" ], response.parsed_body.dig("group_class", "rates").pluck("label")
    assert_equal %w[2 3 5], GroupClass.sole.rates.keys
  end

  # The class, with Marcus, Priya and Sarah in it and paying by card.
  def class_of_three
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
    create_class(duration_minutes: 60)
    GroupClass.find(response.parsed_body.dig("group_class", "id")).tap do |group_class|
      at_sample_time { %i[marcus priya sarah_koh].each { GroupClasses::Join.new(group_class, users(_1), now: Time.current, myself: true).call } }
    end
  end

  test "somebody joined since the question about a late cancel: nothing is saved, and one more press answers what it says now" do
    with_payments do
      group_class = class_of_three
      travel_to(t("2026-12-16 07:00")) do
        GroupClasses::Leave.new(group_class, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: Time.current).call
        ask = -> { get("/api/v1/coach/requests", headers: auth(:daniel)); response.parsed_body["late_class_cancels"].sole }
        old = ask.call
        answer = "/api/v1/coach/group_classes/#{group_class.id}/late_cancels/#{old['id']}"
        send_choice = ->(asked) { post(answer, params: { counts: false, shown: asked["shown"] }, headers: auth(:daniel), as: :json) }
        give_card(users(:lisa))
        GroupClasses::Join.new(group_class.reload, users(:lisa), now: Time.current, myself: true).call

        send_choice.call(old)
        assert_response :conflict
        assert_equal [ "shown_changed", "What the other students pay has changed, so nothing is saved yet. Check it and choose again." ],
                     response.parsed_body["error"].values_at("code", "message")
        assert_nil group_class.places.find(old["id"]).still_counts

        now = ask.call
        assert_not_equal old["choices"], now["choices"]
        send_choice.call(now)
        assert_response :ok
        assert_same_when_sent_again
        assert_equal false, group_class.places.find(old["id"]).still_counts
      end
    end
  end

  test "a student who cancelled late waits in the requests, and the answer comes back on the class" do
    with_payments do
      group_class = class_of_three
      travel_to(t("2026-12-16 07:00")) do
        GroupClasses::Leave.new(group_class, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: Time.current).call
        get "/api/v1/coach/requests", headers: auth(:daniel)
        asked = response.parsed_body["late_class_cancels"].sole
        assert_equal group_class.id, asked.dig("group_class", "id")
        assert_equal "What do the other 2 students pay?", asked["question"]

        answer = "/api/v1/coach/group_classes/#{group_class.id}/late_cancels/#{asked['id']}"
        post answer, params: {}, headers: auth(:daniel), as: :json
        assert_response :bad_request
        post answer, params: { counts: "maybe" }, headers: auth(:daniel), as: :json
        assert_response :bad_request
        post answer, params: { counts: false }, headers: auth(:other_coach), as: :json
        assert_response :not_found
        post answer, params: { counts: false }, headers: auth(:daniel), as: :json
        assert_response :ok
        assert_equal "Priya cancelled late and pays S$50. You chose that Priya doesn't count towards the class size.",
                     response.parsed_body.dig("group_class", "late_cancels").sole["line"]
        assert_same_when_sent_again
        post answer, params: { counts: true }, headers: auth(:daniel), as: :json
        assert_response :conflict
        assert_equal "not_waiting", error_code
      end
    end
  end

  test "reporting weather: the sheet's times, then the class with what each student pays" do
    with_payments do
      group_class = class_of_three
      group_class.update!(weather_step_minutes: 15)
      path = "/api/v1/coach/group_classes/#{group_class.id}"
      at_sample_time { get "#{path}/weather_options", headers: auth(:daniel) }
      assert_equal "not_reportable", error_code

      travel_to(t("2026-12-16 08:22")) do
        get "#{path}/weather_options", headers: auth(:other_coach)
        assert_response :not_found
        get "#{path}/weather_options", headers: auth(:daniel)
        assert_response :ok
        assert_matches_example "coach_group_class_weather_options.json", response.parsed_body
        stop = response.parsed_body["stop_times"].last
        post "#{path}/weather_report", params: { stopped_at: "soon" }, headers: auth(:daniel), as: :json
        assert_equal "invalid_time", error_code
        post "#{path}/weather_report", params: { stopped_at: stop["stopped_at"] }, headers: auth(:daniel), as: :json
        assert_response :created
        assert_equal [ "Weather stopped the class at 8:20 am. 30 min counts as played, so each student pays S$25.", false ],
                     response.parsed_body["group_class"].values_at("weather_line", "can_report_weather")
        assert_same_when_sent_again
      end
    end
  end
end
