require "test_helper"

# Coach set-up (slice 6): becoming a coach, the set-up path's progress, settings, weekly hours and
# sports, end to end.
class CoachSetupApiTest < ActionDispatch::IntegrationTest
  def error_code = response.parsed_body.dig("error", "code")
  def error_message = response.parsed_body.dig("error", "message")
  def body = response.parsed_body
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  def patch_settings(fixture, **changes)
    patch "/api/v1/coach/settings", params: changes, headers: auth(fixture), as: :json
  end

  def put_hours(fixture, days)
    put "/api/v1/coach/weekly_hours", params: { days: days }, headers: auth(fixture), as: :json
  end

  test "a login with no role becomes a coach with a profile; a second call changes nothing" do
    User.create!(email: "wei.ling@example.sg", name: "Wei Ling Tan", roles: [], password: "correct-horse")
    post "/api/v1/sessions", params: { email: "wei.ling@example.sg", password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))

    get "/api/v1/coach/settings", headers: headers
    assert_response :forbidden

    post "/api/v1/coach/profile", headers: headers, as: :json
    assert_response :created
    assert_equal [ "coach" ], body.dig("user", "roles")
    assert_equal [ "1 of 6 done", "sport" ], body["setup"].values_at("label", "next_step")
    assert_equal({ "key" => "account", "title" => "Account", "line" => "Signed in with email", "done" => true }, body.dig("setup", "steps", 0))
    assert_equal "wei-ling-tan", User.find_by!(email: "wei.ling@example.sg").coach_profile.slug

    post "/api/v1/coach/profile", headers: headers, as: :json
    assert_response :ok
    assert_equal 1, CoachProfile.where(user: User.find_by!(email: "wei.ling@example.sg")).count
    get "/api/v1/coach/settings", headers: headers
    assert_response :ok
  end

  test "About you: a coach writes it, reads it as typed, and empties it" do
    patch_settings(:daniel, about: "  Junior squads since 2012.\r\n\r\nI play on clay.\n ")
    assert_response :ok
    assert_equal [ "Junior squads since 2012.\n\nI play on clay.", 2_000 ], [ body.dig("settings", "about"), body["about_max"] ]

    patch_settings(:daniel, custom_times: false)
    assert_equal "Junior squads since 2012.\n\nI play on clay.", body.dig("settings", "about"), "another setting leaves it"

    patch_settings(:daniel, about: "  \n ")
    assert_response :ok
    assert_nil body.dig("settings", "about")
    assert_nil coach_profiles(:daniel).reload.bio
  end

  test "About you: one over the limit, or that isn't text, is refused and nothing changes" do
    coach_profiles(:daniel).update!(bio: "Junior squads.")
    patch_settings(:daniel, about: "a" * 2_000)
    assert_response :ok
    patch_settings(:daniel, about: "a" * 2_001)
    assert_response :unprocessable_entity
    assert_equal [ "invalid_setting", "Keep About you to 2,000 characters. This has 2,001." ], [ error_code, error_message ]
    patch_settings(:daniel, about: [ "a" ])
    assert_response :unprocessable_entity
    assert_equal 2_000, coach_profiles(:daniel).reload.bio.length
  end

  test "a student who becomes a coach keeps being a student" do
    post "/api/v1/coach/profile", headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal %w[student parent coach], body.dig("user", "roles")
  end

  test "the settings start at the defaults, with every choice and a line for each" do
    get "/api/v1/coach/settings", headers: auth(:new_coach)
    assert_response :ok
    assert_matches_example "coach_settings.json", body
    assert_equal({ "cancellation_window_hours" => 24, "cancellation_night_before" => nil, "minimum_notice_hours" => 0,
                   "travel_minutes" => 0, "weather_step_minutes" => 15, "reschedule_times_limit" => nil,
                   "trips_start_from" => nil, "trips_start_place_id" => nil, "trips_start_address" => nil, "surcharge_tiers" => [], "surcharge_when_no_trip" => false, "tags" => [],
                   "custom_times" => true, "confirm_same_time_accept" => true, "in_find_a_coach" => true, "about" => nil }, body["settings"])
    assert_equal [ "2 hours before", "4 hours before", "6 hours before", "12 hours before", "24 hours before", "48 hours before",
                   "72 hours before", "6 pm the night before", "7 pm the night before", "8 pm the night before",
                   "9 pm the night before", "10 pm the night before" ], body.dig("choices", "cancellation").map { _1["label"] }
    assert_equal [ "No limit", "No reschedules", "1 time", "2 times", "3 times", "5 times" ], body.dig("choices", "reschedule_times").map { _1["label"] }
    assert_equal [ "15 minutes", "20 minutes", "30 minutes", "1 hour", "Whole lesson" ], body.dig("choices", "weather_step").map { _1["label"] }
    assert_equal [ "Balls provided", "Kid-friendly", "Group lessons", "Court provided", "Court booking required" ],
                 body.dig("choices", "tags").map { _1["label"] }
    assert_equal "Students can cancel free until 24 hours before a lesson. Lessons already booked keep the window they were booked with.",
                 body.dig("lines", "cancellation")
  end

  test "PATCH changes only the settings sent; the night-before window replaces the hours and back" do
    patch_settings(:new_coach, cancellation_night_before: "20:00", travel_minutes: 15, tags: %w[court_provided kid_friendly])
    assert_response :ok
    assert_equal [ nil, "20:00", 15, %w[kid_friendly court_provided], 15 ],
                 body["settings"].values_at("cancellation_window_hours", "cancellation_night_before", "travel_minutes", "tags", "weather_step_minutes")
    assert_equal "Students can cancel free until 8 pm the night before a lesson. Lessons already booked keep the window they were booked with.",
                 body.dig("lines", "cancellation")
    assert_equal "Students can't book the 15 minutes before or after a lesson, so you have time to travel.", body.dig("lines", "travel")

    patch_settings(:new_coach, cancellation_window_hours: 6, reschedule_times_limit: 0, minimum_notice_hours: 3)
    assert_response :ok
    assert_equal [ 6, nil, 0, 3 ], body["settings"].values_at("cancellation_window_hours", "cancellation_night_before", "reschedule_times_limit", "minimum_notice_hours")
    assert_equal "Students can't ask to move a lesson; they can still cancel. You can still offer them a new time.", body.dig("lines", "reschedule_times")
    assert_equal "Students can't book a lesson that starts within 3 hours.", body.dig("lines", "minimum_notice")

    patch_settings(:new_coach, reschedule_times_limit: nil, weather_step_minutes: 0)
    assert_nil body.dig("settings", "reschedule_times_limit")
    assert_equal "If weather stops a lesson, the whole lesson counts as played, however early it stops. Lessons already booked keep their choice.",
                 body.dig("lines", "weather_step")
  end

  # Spec, "A custom time, 11 Dec 2026": the switch starts on.
  test "custom times are on until the coach turns them off, and the line under the switch says what that means" do
    patch_settings(:new_coach, custom_times: false)
    assert_response :ok
    assert_equal [ false, "Students pick from the times in your weekly hours." ], [ body.dig("settings", "custom_times"), body.dig("lines", "custom_times") ]
    assert_not coach_profiles(:new_coach).reload.custom_times

    patch_settings(:new_coach, custom_times: true)
    assert_equal [ true, "Students can ask for a time of their own, even outside your weekly hours. You accept or decline it." ],
                 [ body.dig("settings", "custom_times"), body.dig("lines", "custom_times") ]
  end

  test "the coach turns off, and back on, being asked before accepting one of several requests for a time" do
    patch_settings(:new_coach, confirm_same_time_accept: false)
    assert_response :ok
    assert_equal false, body.dig("settings", "confirm_same_time_accept")
    assert_equal "When students ask for the same time, Accept answers at once and declines the others.",
                 body.dig("lines", "confirm_same_time_accept")
    patch_settings(:new_coach, confirm_same_time_accept: true)
    assert_equal true, body.dig("settings", "confirm_same_time_accept")
  end

  test "a setting that isn't one of its choices is 422 invalid_setting and nothing changes" do
    [ { travel_minutes: 7 }, { cancellation_window_hours: 3 }, { cancellation_night_before: "17:00" }, { cancellation_night_before: "8pm" },
      { weather_step_minutes: "soon" }, { reschedule_times_limit: 4 }, { tags: [ "free_coffee" ] }, { surcharge_when_no_trip: "yes" },
      { trips_start_from: "x" * 121 }, { custom_times: "off" }, { custom_times: nil }, { confirm_same_time_accept: "no" },
      { in_find_a_coach: "off" }, { in_find_a_coach: nil }, { tags: %w[trial_class] } ].each do |change|
      patch_settings(:new_coach, **change)
      assert_response :unprocessable_entity, change.inspect
      assert_equal "invalid_setting", error_code
    end
    patch_settings(:new_coach, travel_minutes: 10, cancellation_window_hours: 5)
    assert_response :unprocessable_entity
    assert_equal "Pick one of the cancellation windows.", error_message
    ben = coach_profiles(:new_coach).reload
    assert_equal [ 0, 24 ], [ ben.travel_minutes, ben.cancellation_window_hours ]
  end

  test "where trips start is picked while place search works, and the same words keep their place" do
    with_places do
      post "/api/v1/places", params: { google_place_id: "ChIJkallang01" }, headers: auth(:new_coach), as: :json
      place = Place.sole

      # Only typed: refused, and nothing is saved.
      patch_settings(:new_coach, trips_start_from: "Tampines Street 81", surcharge_when_no_trip: true)
      assert_response :unprocessable_entity
      assert_equal [ "place_pick", "Pick the place from the suggestions." ], [ error_code, error_message ]
      ben = coach_profiles(:new_coach).reload
      assert_equal [ nil, false ], [ ben.trips_start_from, ben.surcharge_when_no_trip ]

      # An id that is no saved place.
      patch_settings(:new_coach, trips_start_from: "Kallang Tennis Centre", trips_start_place_id: SecureRandom.uuid)
      assert_response :unprocessable_entity
      assert_equal "place_pick", error_code

      patch_settings(:new_coach, trips_start_from: "Kallang Tennis Centre", trips_start_place_id: place.id)
      assert_response :ok
      assert_equal [ "Kallang Tennis Centre", place.id, "Kallang Tennis Centre, 52 Stadium Rd, Singapore" ],
                   body["settings"].values_at("trips_start_from", "trips_start_place_id", "trips_start_address")

      # The sheet saves the other surcharge settings with the same words and no id: the place stays.
      patch_settings(:new_coach, trips_start_from: "Kallang Tennis Centre", surcharge_when_no_trip: true)
      assert_response :ok
      assert_equal [ place.id, true ], body["settings"].values_at("trips_start_place_id", "surcharge_when_no_trip")

      # A setting that isn't the start leaves it alone.
      patch_settings(:new_coach, travel_minutes: 15)
      assert_response :ok
      assert_equal place.id, body.dig("settings", "trips_start_place_id")

      # Other words are another place: they need a pick of their own.
      patch_settings(:new_coach, trips_start_from: "Kallang Squash Centre")
      assert_response :unprocessable_entity
      assert_equal [ "Kallang Tennis Centre", place ], coach_profiles(:new_coach).reload.then { [ _1.trips_start_from, _1.trips_start_place ] }

      # Blank clears the words and the place.
      patch_settings(:new_coach, trips_start_from: "  ")
      assert_response :ok
      assert_equal [ nil, nil, nil ], body["settings"].values_at("trips_start_from", "trips_start_place_id", "trips_start_address")
    end
  end

  test "where trips start may be typed while place search can't be reached, and a typed one is kept" do
    with_places do |google|
      google.down = true
      patch_settings(:new_coach, trips_start_from: "Tampines Street 81")
      assert_response :ok
      assert_equal [ "Tampines Street 81", nil ], body["settings"].values_at("trips_start_from", "trips_start_place_id")

      # Search is back: the start typed earlier stays as it is when the other settings are saved.
      google.down = false
      patch_settings(:new_coach, trips_start_from: "Tampines Street 81", surcharge_when_no_trip: true)
      assert_response :ok
      assert_equal [ "Tampines Street 81", nil, true ],
                   body["settings"].values_at("trips_start_from", "trips_start_place_id", "surcharge_when_no_trip")
    end
  end

  test "distance surcharges: tiers are saved nearest first, with the start and the no-trip choice" do
    patch_settings(:new_coach, surcharge_tiers: [ { km: 10, dollars: 40 }, { km: 5, dollars: 30 } ],
                               trips_start_from: "  Tampines   Street 81 ", surcharge_when_no_trip: true)
    assert_response :ok
    assert_equal [ { "km" => 5, "dollars" => 30 }, { "km" => 10, "dollars" => 40 } ], body.dig("settings", "surcharge_tiers")
    assert_equal [ "Tampines Street 81", true ], body["settings"].values_at("trips_start_from", "surcharge_when_no_trip")
    assert_equal [ { "km" => 5, "cents" => 3000 }, { "km" => 10, "cents" => 4000 } ], coach_profiles(:new_coach).reload.surcharge_tiers

    [ [ { km: 5, dollars: 30.5 } ], [ { km: 5, dollars: 30 }, { km: 5, dollars: 40 } ], (1..6).map { { km: _1, dollars: 10 } },
      [ { km: 5 } ], "far" ].each do |tiers|
      patch_settings(:new_coach, surcharge_tiers: tiers)
      assert_response :unprocessable_entity, tiers.inspect
      assert_equal "invalid_setting", error_code
    end
    assert_equal 2, coach_profiles(:new_coach).reload.surcharge_tiers.size
  end

  test "a lesson keeps the window and weather step it was booked with" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    patch_settings(:daniel, cancellation_night_before: "21:00", weather_step_minutes: 30)
    link = { student: { new: true }, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
             place_chosen_by: "coach", location_name: "Condo court", court_booker: "student" }
    at_sample_time { post "/api/v1/coach/lesson_links", params: link, headers: auth(:daniel), as: :json }
    assert_response :created
    lesson = Lesson.find(body["lesson_id"])
    assert_equal [ 21 * 60, 30 ], [ lesson.cancellation_night_before_minute, lesson.weather_step_minutes ]
    assert_equal t("2026-12-15 21:00"), lesson.cancellation_window_closes_at

    patch_settings(:daniel, cancellation_window_hours: 48, weather_step_minutes: 15)
    lesson.reload
    assert_equal [ 21 * 60, 30 ], [ lesson.cancellation_night_before_minute, lesson.weather_step_minutes ]
  end

  test "weekly hours: the week is replaced, each day listed, a day not sent is a day off" do
    put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "17:00", ends: "21:00" }, { starts: "07:00", ends: "10:00" } ] },
                            { weekday: 6, blocks: [ { starts: "07:30", ends: "24:00" } ] } ])
    assert_response :ok
    assert_matches_example "coach_weekly_hours.json", body
    monday, tuesday = body["days"].first(2)
    assert_equal [ "Mon", [ "7:00 am – 10:00 am", "5:00 pm – 9:00 pm" ], nil ], [ monday["name"], monday["blocks"].map { _1["label"] }, monday["line"] ]
    assert_equal [ [], "Day off" ], tuesday.values_at("blocks", "line")
    assert_equal({ "starts" => "07:30", "ends" => "24:00", "label" => "7:30 am – 12:00 am" }, body.dig("days", 5, "blocks", 0))

    put_hours(:new_coach, [ { weekday: 3, blocks: [ { starts: "09:00", ends: "11:00" } ] } ])
    get "/api/v1/coach/weekly_hours", headers: auth(:new_coach)
    assert_equal [ 0, 0, 1, 0, 0, 0, 0 ], body["days"].map { _1["blocks"].size }
  end

  test "a day changed on one phone keeps the days changed on another since it opened the week" do
    hours = ->(from) { [ { starts: from, ends: "12:00" } ] }
    put_hours(:new_coach, [ { weekday: 1, blocks: hours["09:00"] }, { weekday: 2, blocks: hours["09:00"] } ])
    opened = body["days"].map { _1.slice("weekday", "blocks") }
    put_hours(:new_coach, [ { weekday: 1, blocks: hours["07:00"] }, { weekday: 2, blocks: hours["09:00"] } ])

    # The other phone still shows Monday from 9 and changes only Tuesday, to a day off.
    opened[1]["blocks"] = []
    put "/api/v1/coach/weekly_hours", params: { days: opened, changed: [ 2 ] }, headers: auth(:new_coach), as: :json
    assert_response :ok
    assert_equal [ [ "07:00" ], [] ], body["days"].first(2).map { |day| day["blocks"].map { _1["starts"] } }
  end

  # A date from the old app with hours of its own (SingleDateHours). Mon 14 Dec 2026; the usual Monday is 5 to 9 pm.
  test "a date with its own hours is listed until it is over, stays when the week is saved, and the coach can go back to the usual hours" do
    coach = coach_profiles(:new_coach)
    [ [ "2026-12-14", 9, 10 ], [ "2026-12-14", 15, 17 ], [ "2026-12-07", 9, 10 ] ].each do |on, from, to|
      SingleDateHours.create!(coach_profile: coach, on: on, start_minute: from * 60, end_minute: to * 60)
    end
    at_sample_time { put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "17:00", ends: "21:00" } ] } ]) }
    assert_matches_example "coach_weekly_hours.json", body
    assert_equal [ { "date" => "2026-12-14", "name" => "Mon 14 Dec", "hours" => "9:00 am – 10:00 am, 3:00 pm – 5:00 pm" } ], body["other_dates"]

    monday = -> { Coach::FreeSlots.new(CoachProfile.find(coach.id), date: Date.new(2026, 12, 14), length_minutes: 60, now: t("2026-12-12 08:45")) }
    assert_equal %w[09:00 15:00 15:30 16:00], monday.call.starts_to_book.map { _1.first.strftime("%H:%M") }
    outside = -> { Requests::CustomTime.outside_hours?(CoachProfile.find(coach.id), t("2026-12-14 17:00"), t("2026-12-14 18:00")) }
    assert outside.call

    at_sample_time { delete "/api/v1/coach/weekly_hours/other_dates/2026-12-14", headers: auth(:daniel) }
    assert_response :ok
    assert outside.call, "another coach changes nothing of theirs"

    2.times do
      at_sample_time { delete "/api/v1/coach/weekly_hours/other_dates/2026-12-14", headers: auth(:new_coach) }
      assert_response :ok
      assert_empty body["other_dates"]
    end
    assert_equal "17:00", monday.call.starts_to_book.first.first.strftime("%H:%M")
    assert_not outside.call

    [ "monday", "9" * 200 ].each do |date|
      at_sample_time { delete "/api/v1/coach/weekly_hours/other_dates/#{date}", headers: auth(:new_coach) }
      assert_response :unprocessable_entity
    end
  end

  test "hours that touch are saved as one, so a lesson across the join can be booked" do
    put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "12:00", ends: "15:00" }, { starts: "09:00", ends: "12:00" },
                                                    { starts: "18:00", ends: "20:00" } ] } ])
    assert_response :ok
    assert_equal [ "9:00 am – 3:00 pm", "6:00 pm – 8:00 pm" ], body.dig("days", 0, "blocks").map { _1["label"] }

    coach = coach_profiles(:new_coach).reload
    slots = Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 14), length_minutes: 90, now: t("2026-12-12 08:45")).call[:slots]
    assert_includes slots.map { _1[:starts_at].to_s }, t("2026-12-14 11:00").iso8601
  end

  test "weekly hours that don't fit the rules are 422 invalid_hours and the week stays" do
    put_hours(:new_coach, [ { weekday: 2, blocks: [ { starts: "09:00", ends: "12:00" } ] } ])
    [ [ { weekday: 1, blocks: [ { starts: "07:15", ends: "10:00" } ] } ],
      [ { weekday: 1, blocks: [ { starts: "07:00", ends: "07:30" } ] } ],
      [ { weekday: 1, blocks: [ { starts: "07:00", ends: "10:00" }, { starts: "09:00", ends: "11:00" } ] } ],
      [ { weekday: 8, blocks: [] } ],
      [ { weekday: 1, blocks: [] }, { weekday: 1, blocks: [] } ],
      [ { weekday: 1, blocks: [ { starts: "07:00" } ] } ] ].each do |days|
      put_hours(:new_coach, days)
      assert_response :unprocessable_entity, days.inspect
      assert_equal "invalid_hours", error_code
    end
    assert_equal [ [ 2, 540, 720 ] ], coach_profiles(:new_coach).weekly_availabilities.map { [ _1.weekday, _1.start_minute, _1.end_minute ] }
  end

  test "sports: pick one from the list, set its rate, and a link waits for the rate" do
    get "/api/v1/coach/sports", headers: auth(:new_coach)
    assert_response :ok
    assert_equal [ [], [ "Tennis" ] ], [ body["sports"], body["choices"].map { _1["name"] } ]

    post "/api/v1/coach/sports", params: { sport_id: sports(:tennis).id }, headers: auth(:new_coach), as: :json
    assert_response :created
    assert_matches_example "coach_sports.json", body
    tennis = body["sports"].sole
    assert_equal [ "Tennis", nil, nil ], tennis.values_at("name", "hourly_rate_cents", "rate_label")
    assert_empty body["choices"]

    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60 }, headers: auth(:new_coach)
    end
    assert_response :conflict
    assert_equal [ "rate_needed", "Set your hourly rate for Tennis first." ], [ error_code, error_message ]

    patch "/api/v1/coach/sports/#{tennis['id']}", params: { hourly_rate_cents: 50 }, headers: auth(:new_coach), as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_rate", error_code
    patch "/api/v1/coach/sports/#{tennis['id']}", params: { hourly_rate_cents: 9000 }, headers: auth(:new_coach), as: :json
    assert_response :ok
    assert_equal [ 9000, "S$90 an hour" ], body["sports"].sole.values_at("hourly_rate_cents", "rate_label")
  end

  test "a typed sport joins the list for everyone, whatever its case" do
    post "/api/v1/coach/sports", params: { name: " pickleball " }, headers: auth(:new_coach), as: :json
    assert_response :created
    assert_equal [ "Tennis", "Pickleball" ].sort, Sport.pluck(:name).sort
    assert_equal "Pickleball", body["sports"].sole["name"]

    post "/api/v1/coach/sports", params: { name: "PICKLEBALL" }, headers: auth(:daniel), as: :json
    assert_response :created
    assert_equal 2, Sport.count
    assert_equal [ "Pickleball" ], body["sports"].map { _1["name"] }

    post "/api/v1/coach/sports", params: { name: "!!" }, headers: auth(:new_coach), as: :json
    assert_equal [ 422, "sport_name" ], [ response.status, error_code ]
    post "/api/v1/coach/sports", params: { sport_id: SecureRandom.uuid }, headers: auth(:new_coach), as: :json
    assert_equal [ 422, "sport_unknown" ], [ response.status, error_code ]
  end

  test "a sport with lessons still to come can't be removed; one without can" do
    daniel_tennis = CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    at_sample_time { delete "/api/v1/coach/sports/#{daniel_tennis.id}", headers: auth(:daniel) }
    assert_response :conflict
    assert_equal [ "sport_in_use", "You have Tennis lessons still to come. Cancel them, or let them finish, first." ], [ error_code, error_message ]

    ben_tennis = CoachSport.create!(coach_profile: coach_profiles(:new_coach), sport: sports(:tennis), hourly_rate_cents: 8000)
    delete "/api/v1/coach/sports/#{ben_tennis.id}", headers: auth(:new_coach)
    assert_response :ok
    assert_empty body["sports"]
    delete "/api/v1/coach/sports/#{ben_tennis.id}", headers: auth(:new_coach)
    assert_response :not_found
    patch "/api/v1/coach/sports/#{daniel_tennis.id}", params: { hourly_rate_cents: 9000 }, headers: auth(:new_coach), as: :json
    assert_response :not_found
  end

  test "a sport with a group class still to come, or a weekly class going on, can't be removed" do
    ben = coach_profiles(:new_coach)
    tennis = CoachSport.create!(coach_profile: ben, sport: sports(:tennis), hourly_rate_cents: 8000)
    refused = "You have Tennis group classes still to come. Cancel them, or let them finish, first."
    [ false, true ].each do |weekly|
      travel_to t("2026-12-12 08:45")
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: weekly, location_name: "Kallang Tennis Centre",
                 capacity: 2, min_students: 1, rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ] }
      group_class = GroupClasses::Create.new(ben, ActionController::Parameters.new(params), now: Time.current).call
      delete "/api/v1/coach/sports/#{tennis.id}", headers: auth(:new_coach)
      assert_equal [ 409, "sport_in_use", refused ], [ response.status, error_code, error_message ]
      group_class.update!(status: "cancelled", cancelled_reason: "coach") unless weekly
    end

    GroupClass.where(coach_profile: ben).update_all(status: "cancelled")
    delete "/api/v1/coach/sports/#{tennis.id}", headers: auth(:new_coach)
    assert_equal [ 409, "sport_in_use" ], [ response.status, error_code ]
    GroupClassSeries.where(coach_profile: ben).update_all(status: "cancelled")
    delete "/api/v1/coach/sports/#{tennis.id}", headers: auth(:new_coach)
    assert_response :ok
  end

  test "until students can book, the set-up path and the booking page say what is missing" do
    ben = coach_profiles(:new_coach)
    missing = lambda do
      get "/api/v1/coach/setup", headers: auth(:new_coach)
      setup = body["to_book"]
      get "/api/v1/coach/booking_page", headers: auth(:new_coach)
      assert_equal [ setup, Requests::Book.open?(ben) ], [ body["to_book"], setup.nil? ]
      setup&.values_at("step", "title", "line")
    end

    # The same first step as "Get set up" beside it.
    assert_equal [ "sport", "Add your sport so students can book",
                   "Students can't book on this page yet. Still to add: your sport, your rate, and your weekly hours." ], missing.call

    put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "07:00", ends: "10:00" } ] } ])
    assert_equal [ "sport", "Add your sport so students can book",
                   "Students can't book on this page yet. Still to add: your sport and your rate." ], missing.call

    tennis = CoachSport.create!(coach_profile: ben, sport: sports(:tennis))
    assert_equal [ "rate", "Set your rate so students can book", "Students can't book on this page yet. Still to add: your rate." ], missing.call

    tennis.update!(hourly_rate_cents: 8000)
    assert_nil missing.call
    put_hours(:new_coach, [])
    assert_equal [ "hours", "Set your hours so students can book", "Students can't book on this page yet. Still to add: your weekly hours." ], missing.call
    put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "07:00", ends: "10:00" } ] } ])
    # A second sport with no rate leaves the first one open to book.
    CoachSport.create!(coach_profile: ben, sport: Sport.create!(name: "Padel"))
    assert_nil missing.call
  end

  test "the booking page says strangers find the coach in Find a coach, only while they do and until the Invite step is done" do
    line = lambda do
      get "/api/v1/coach/booking_page", headers: auth(:new_coach)
      body["find_coach_line"]
    end
    assert_nil line.call, "nobody can book yet"
    CoachSport.create!(coach_profile: coach_profiles(:new_coach), sport: sports(:tennis), hourly_rate_cents: 8000)
    put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "07:00", ends: "10:00" } ] } ])
    assert_equal "Students who don't know you yet can find you in Find a coach too. You can turn that off in Settings.", line.call
    coach_profiles(:new_coach).update!(in_find_a_coach: false)
    assert_nil line.call
    coach_profiles(:new_coach).update!(in_find_a_coach: true, invite_step_done_at: Time.current)
    assert_nil line.call, "the set-up step is done"
  end

  test "the set-up path counts what the coach has saved, and the Invite step when they share their page" do
    get "/api/v1/coach/setup", headers: auth(:new_coach)
    assert_response :ok
    assert_matches_example "coach_setup.json", body
    assert_equal [ "Get set up", "1 of 6 done", "sport", false ], body.values_at("title", "label", "next_step", "complete")
    assert_equal [ "Account", "Sport", "Rate and packages", "Weekly hours", "Photo and showcase video", "Invite your students" ],
                 body["steps"].map { _1["title"] }

    CoachSport.create!(coach_profile: coach_profiles(:new_coach), sport: sports(:tennis), hourly_rate_cents: 8000)
    put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "07:00", ends: "10:00" } ] } ])
    post "/api/v1/coach/setup/invite_done", headers: auth(:new_coach), as: :json
    assert_response :ok
    assert_equal [ "5 of 6 done", "photo_video" ], body.values_at("label", "next_step")
    assert_equal [ "Tennis", "S$80 an hour", "Mon" ], body["steps"].values_at(1, 2, 3).map { _1["line"] }

    morning = [ { starts: "07:00", ends: "10:00" } ]
    { [ 6, 1, 3 ] => "Mon, Wed, Sat", (1..7).to_a => "Every day", [] => "When students can book you" }.each do |days, line|
      put_hours(:new_coach, days.map { { weekday: _1, blocks: morning } })
      get "/api/v1/coach/setup", headers: auth(:new_coach)
      assert_equal line, body["steps"][3]["line"]
    end
    put_hours(:new_coach, [ { weekday: 1, blocks: morning } ])

    coach_profiles(:new_coach).update!(photo_url: "https://hicoach.app/images/coaches/ben-ong.jpg")
    get "/api/v1/coach/setup", headers: auth(:new_coach)
    assert_equal [ "6 of 6 done", nil, true ], body.values_at("label", "next_step", "complete"), "a video isn't needed"
    # A video without a photo isn't enough.
    coach_profiles(:new_coach).update!(photo_url: nil, video_key: "coaches/#{coach_profiles(:new_coach).id}/video/ben.mp4")
    get "/api/v1/coach/setup", headers: auth(:new_coach)
    assert_equal [ "5 of 6 done", "photo_video", "Add your photo" ], [ *body.values_at("label", "next_step"), body["steps"][4]["line"] ]
  end

  test "a student only added to the Invite list doesn't finish the Invite step; sending does" do
    ben = coach_profiles(:new_coach)
    invite = lambda do
      get "/api/v1/coach/setup", headers: auth(:new_coach)
      body["steps"][5].values_at("line", "done")
    end
    assert_equal [ "Share your booking page", false ], invite.call
    rachel = ben.invited_students.create!(name: "Rachel Lee", mobile: "81239876")
    assert_equal [ "1 student added, not sent yet", false ], invite.call
    ben.invited_students.create!(name: "Ann Lee", mobile: "81239877")
    assert_equal [ "2 students added, not sent yet", false ], invite.call

    post "/api/v1/coach/invited_students/#{rachel.id}/sent", headers: auth(:new_coach)
    assert_response :ok
    assert_equal [ "Share your booking page", true ], invite.call
  end

  test "a coach who moved from the old app is told what is still to do, their bank account too, and isn't welcomed as new" do
    ben = coach_profiles(:new_coach)
    travel_to(t("2026-12-12 08:45")) do
      V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: ben.id, created_at: Time.current)
      CoachSport.create!(coach_profile: ben, sport: sports(:tennis), hourly_rate_cents: 8000)
      put_hours(:new_coach, [ { weekday: 1, blocks: [ { starts: "07:00", ends: "10:00" } ] } ])
      with_payments do
        get "/api/v1/coach/setup", headers: auth(:new_coach)
        assert_equal [ "Finish your move", "4 of 7 done", "bank_account" ], body.values_at("title", "label", "next_step")
        assert_equal({ "key" => "bank_account", "title" => "Bank account", "line" => "Add your bank account to withdraw.", "done" => false },
                     body["steps"][4])

        coach_profiles(:daniel).bank_accounts.current.first.dup.update!(coach_profile: ben, recipient_id: "ben_moved")
        get "/api/v1/coach/home", headers: auth(:new_coach)
        assert_equal [ "5 of 7 done", "photo_video" ], body["setup"].values_at("label", "next_step")
        assert_equal "DBS / POSB account ending 4321", body["setup"]["steps"][4]["line"]
      end

      get "/api/v1/coach/setup", headers: auth(:new_coach)
      assert_equal "4 of 6 done", body["label"], "nothing can be paid out without Airwallex's keys, so no bank account is asked for"
    end
  end

  test "a coach's reschedule limit caps the times the coach offers, and with reschedules off they offer one" do
    times = %w[2026-12-13T09:00:00+08:00 2026-12-16T07:00:00+08:00 2026-12-16T08:00:00+08:00]
    path = "/api/v1/coach/lessons/#{lessons(:chloe_today).id}/reschedule_requests"
    coach_profiles(:daniel).update!(reschedule_times_limit: 2)
    at_sample_time { post path, params: { times: times, scope: "this_lesson" }, headers: auth(:daniel), as: :json }
    assert_equal [ 422, "too_many_times", "Offer up to 2 times." ], [ response.status, error_code, error_message ]

    coach_profiles(:daniel).update!(reschedule_times_limit: 0)
    at_sample_time { post path, params: { times: times.first(2), scope: "this_lesson" }, headers: auth(:daniel), as: :json }
    assert_equal [ 422, "too_many_times", "Offer one new time." ], [ response.status, error_code, error_message ]
    at_sample_time { post path, params: { times: times.first(1), scope: "this_lesson" }, headers: auth(:daniel), as: :json }
    assert_response :created
  end

  # Spec, "Decisions of 21 Dec 2026".
  test "a coach takes themselves out of Find a coach and comes back; the points line stays away meanwhile" do
    coach = coach_profiles(:daniel)
    at_sample_time do
      5.times { |n| coach.penalty_points.create!(reason: "added_by_staff", added_by: users(:daniel), note: "Test", given_at: Time.current - n.hours) }
      patch_settings(:daniel, in_find_a_coach: false)
      assert_equal [ false, "You're not in Find a coach. Anyone with your link can still book you.", nil ],
                   [ body.dig("settings", "in_find_a_coach"), body.dig("lines", "in_find_a_coach"), body.dig("find_coach", "hidden_line") ]

      patch_settings(:daniel, in_find_a_coach: true)
      assert_equal [ true, "Students who don't know you yet can find you and your open group classes." ],
                   [ body.dig("settings", "in_find_a_coach"), body.dig("lines", "in_find_a_coach") ]
      assert_match "hidden from Find a coach", body.dig("find_coach", "hidden_line")
    end
  end

  # Slice 11, piece 10.
  test "the settings say how Find a coach uses the trip start, and that the coach is hidden from 5 points to 4" do
    coach = coach_profiles(:daniel)
    at_sample_time do
      get "/api/v1/coach/settings", headers: auth(:daniel)
      assert_equal [ nil, "Find a coach shows students how far this is from their area. They never see the place." ],
                   body["find_coach"].values_at("hidden_line", "trips_start_line")

      5.times { |n| coach.penalty_points.create!(reason: "added_by_staff", added_by: users(:daniel), note: "Test", given_at: Time.current - n.hours) }
      get "/api/v1/coach/settings", headers: auth(:daniel)
      assert_equal "You're hidden from Find a coach until you have fewer than 5 penalty points. Your students can still book you.",
                   body.dig("find_coach", "hidden_line")

      coach.penalty_points.standing.first.update!(removed_at: Time.current, removed_by: users(:daniel), removed_note: "Mistake")
      get "/api/v1/coach/settings", headers: auth(:daniel)
      assert_nil body.dig("find_coach", "hidden_line"), "back in Find a coach at 4"
    end
  end
end
