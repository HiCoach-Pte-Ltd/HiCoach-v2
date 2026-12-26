require "test_helper"

class CoachHolidaysApiTest < ActionDispatch::IntegrationTest
  def example(name) = JSON.parse(Rails.root.join("..", "docs", "api", "examples", name).read)
  def error_code = response.parsed_body.dig("error", "code")
  def now = t("2026-12-12 08:45")

  def without_the_christmas_holiday
    coach_holidays(:daniel_christmas).destroy!
    SeriesWeek.delete_all
    # Chloe's lessons are paid with Lisa's credit: an hour of it for the week Extend makes.
    give_credit(users(:lisa), 60)
    RecurringSeries.where(status: "active").find_each { Series::Extend.new(_1, now: now).call }
  end

  def get_preview(params, as: :daniel)
    travel_to(now) { get "/api/v1/coach/holidays/preview", params: params, headers: auth(as) }
  end

  def post_holiday(params, as: :daniel)
    travel_to(now) { post "/api/v1/coach/holidays", params: params, headers: auth(as), as: :json }
  end

  # The lessons are made by Series::Extend, so their ids are new each run: the example's take the ids of the
  # lessons found by their start times (Thu 24 Dec 6:00 pm, Sat 26 Dec 11:00 am).
  def with_christmas_lesson_ids(expected)
    ids = [ t("2026-12-24 18:00"), t("2026-12-26 11:00") ].map { Lesson.find_by!(starts_at: _1).id }
    expected["lessons"].each_with_index { |entry, i| entry["lesson"]["id"] = ids[i] }
    expected
  end

  test "the preview example is exactly what the endpoint returns (the lessons' ids aside)" do
    without_the_christmas_holiday
    get_preview({ starts_on: "2026-12-24", ends_on: "2026-12-27" })
    assert_response :ok
    expected = with_christmas_lesson_ids(example("coach_holiday_preview.json"))
    assert_equal expected.except("shown"), response.parsed_body.except("shown")
    assert_equal expected["shown"].size, response.parsed_body["shown"].size
    assert_nil response.parsed_body["done"]
  end

  test "the preview changes nothing" do
    without_the_christmas_holiday
    assert_no_difference [ "CoachHoliday.count", "SeriesWeek.count", "Notification.count" ] do
      get_preview({ starts_on: "2026-12-24", ends_on: "2026-12-27" })
    end
    assert_equal [ "confirmed", "confirmed" ], Lesson.where(starts_at: [ t("2026-12-24 18:00"), t("2026-12-26 11:00") ]).pluck(:status)
  end

  test "POST sets the holiday and answers 201 with the preview and done" do
    without_the_christmas_holiday
    post_holiday({ starts_on: "2026-12-24", ends_on: "2026-12-27" })
    assert_response :created
    body = response.parsed_body
    expected = with_christmas_lesson_ids(example("coach_holiday_preview.json"))
    assert_equal expected.except("done", "shown"), body.except("done", "shown")
    assert_equal({ "title" => "2 lessons cancelled",
                   "lines" => [ "Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; Lisa has the credit back." ],
                   "told" => "Sarah Chen and Lisa Moh have been told",
                   "resume" => "Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan.", "long" => nil }, body["done"])
    assert CoachHoliday.exists?(coach_profile: coach_profiles(:daniel), starts_on: "2026-12-24", ends_on: "2026-12-27")

    # Sent again it is set, with nothing more to cancel or tell.
    assert_same_when_sent_again(at: t("2026-12-12 08:46"), except: %w[set_at lessons students what_happens shown done])
    assert_equal [ [], [] ], response.parsed_body.values_at("lessons", "students")
    assert_nil response.parsed_body.dig("done", "told")
  end

  test "sent again with a lesson booked in the holiday since: refused, as it wouldn't cancel that lesson" do
    post_holiday({ starts_on: "2027-01-12", ends_on: "2027-01-12" })
    assert_response :created
    booked = create_confirmed(learner: :marcus, starts_at: t("2027-01-12 10:00"), ends_at: t("2027-01-12 11:00"))
    post_holiday({ starts_on: "2027-01-12", ends_on: "2027-01-12" })
    assert_response :conflict
    assert_equal "confirmed", booked.reload.status
  end

  test "other days that share one with a holiday are refused" do
    post_holiday({ starts_on: "2027-01-11", ends_on: "2027-01-12" })
    post_holiday({ starts_on: "2027-01-11", ends_on: "2027-01-13" })
    assert_response :conflict
    assert_equal "holiday_overlaps", error_code
    assert_equal 1, CoachHoliday.where(starts_on: "2027-01-11").count
  end

  test "a holiday starting before today is refused" do
    post_holiday({ starts_on: "2026-12-11", ends_on: "2026-12-14" })
    assert_response :unprocessable_entity
    assert_equal "invalid_date", error_code
    refute CoachHoliday.exists?(starts_on: "2026-12-11")
  end

  test "dates that are not dates, or end before they start, are 422 invalid_date; missing is 400" do
    [ { starts_on: "tomorrow", ends_on: "2026-12-14" }, { starts_on: "2026-12-14", ends_on: "2026-13-40" },
      { starts_on: "2026-12-16", ends_on: "2026-12-14" } ].each do |params|
      get_preview(params)
      assert_response :unprocessable_entity, params.inspect
      assert_equal "invalid_date", error_code
      post_holiday(params)
      assert_response :unprocessable_entity, params.inspect
    end
    get_preview({ starts_on: "2026-12-14" })
    assert_response :bad_request
    post_holiday({ ends_on: "2026-12-14" })
    assert_response :bad_request
  end

  test "the preview refuses dates that overlap a holiday" do
    get_preview({ starts_on: "2026-12-27", ends_on: "2026-12-30" })
    assert_response :conflict
    assert_equal "holiday_overlaps", error_code
  end

  test "a student, or no token, is refused" do
    get_preview({ starts_on: "2027-01-11", ends_on: "2027-01-12" }, as: :lisa)
    assert_response :forbidden
    travel_to(now) { post "/api/v1/coach/holidays", params: { starts_on: "2027-01-11", ends_on: "2027-01-12" }, as: :json }
    assert_response :unauthorized
  end

  test "another coach's holiday does not overlap" do
    post_holiday({ starts_on: "2026-12-14", ends_on: "2026-12-18" })
    assert_response :created
  end

  def get_list(at = now, as: :daniel)
    travel_to(at) { get "/api/v1/coach/holidays", headers: auth(as) }
    response.parsed_body["holidays"]
  end

  test "the list example is exactly what the endpoint returns" do
    get_list
    assert_response :ok
    assert_equal example("coach_holidays.json"), response.parsed_body
  end

  test "a holiday that runs straight into the next one says the coach is back after the last" do
    # The fixture holiday is Thu 24 – Sun 27 Dec; these two lead up to it, one day after another.
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2026-12-21", ends_on: "2026-12-22")
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2026-12-23", ends_on: "2026-12-23")
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2027-01-04", ends_on: "2027-01-05")
    list = get_list
    assert_equal [ "You're back Mon 28 Dec." ] * 3 + [ "You're back Wed 6 Jan." ], list.map { _1["back"] }
  end

  test "another coach's holiday the next day doesn't change when this coach is back" do
    CoachHoliday.create!(coach_profile: coach_profiles(:new_coach), starts_on: "2026-12-28", ends_on: "2026-12-30")
    assert_equal "You're back Mon 28 Dec.", get_list.find { _1["dates"] == "Thu 24 – Sun 27 Dec" }["back"]
  end

  test "the list has every holiday that hasn't ended, soonest first, and only the coach's own" do
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2027-02-01", ends_on: "2027-02-05")
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2026-12-14", ends_on: "2026-12-14")
    CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2026-12-01", ends_on: "2026-12-05")
    list = get_list
    assert_equal [ "Mon 14 Dec", "Thu 24 – Sun 27 Dec", "Mon 1 – Fri 5 Feb" ], list.map { _1["dates"] }
    assert_equal [ "Starts in 2 days", "Starts in 12 days", "Starts in 7 weeks" ], list.map { _1["when"] }
    assert_equal [ 1, 4, 5 ], list.map { _1["days"] }
    assert_equal "You're back Sat 6 Feb.", list.last["back"]
  end

  test "a holiday on now says so, and one that started before today keeps its first day" do
    first = get_list(t("2026-12-24 09:00")).first
    assert_equal [ true, "On now", false ], first.values_at("on_now", "when", "first_day_stays")
    first = get_list(t("2026-12-26 09:00")).first
    assert_equal [ true, true ], first.values_at("on_now", "first_day_stays")
    assert_equal "Starts tomorrow", get_list(t("2026-12-23 09:00")).first["when"]
    assert_empty get_list(t("2026-12-28 09:00"))
  end

  test "the list is for coaches only" do
    get_list(as: :lisa)
    assert_response :forbidden
  end

  def christmas_path(suffix = "") = "/api/v1/coach/holidays/#{coach_holidays(:daniel_christmas).id}#{suffix}"

  test "the change preview of removing changes nothing and says what comes back" do
    assert_no_difference [ "CoachHoliday.count", "SeriesWeek.count", "Notification.count" ] do
      travel_to(now) { get christmas_path("/change_preview"), headers: auth(:daniel) }
    end
    assert_response :ok
    body = response.parsed_body
    assert_equal [ coach_holidays(:daniel_christmas).id, nil ], [ body.dig("holiday", "id"), body["after"] ]
    assert_equal "2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec.", body["back_line"]
    assert_nil body["done"]
  end

  # Removing the Christmas holiday on Sat 12 Dec. The weeks that come back may have no lesson made yet (id null);
  # where one is made, the example takes its id.
  test "the change preview example is exactly what removing the Christmas holiday returns" do
    travel_to(now) { get christmas_path("/change_preview"), headers: auth(:daniel) }
    assert_response :ok
    expected = example("coach_holiday_change_preview.json")
    expected["holiday"]["id"] = coach_holidays(:daniel_christmas).id
    expected["back"].each { _1["id"] = Lesson.find_by(starts_at: Time.zone.parse(_1["starts_at"]))&.id }
    assert_equal expected.except("shown"), response.parsed_body.except("shown")
    assert_equal expected["shown"].size, response.parsed_body["shown"].size
  end

  test "the change preview with dates shows the new days' lessons" do
    travel_to(now) { get christmas_path("/change_preview"), params: { starts_on: "2026-12-24", ends_on: "2026-12-31" }, headers: auth(:daniel) }
    assert_response :ok
    assert_equal({ "starts_on" => "2026-12-24", "ends_on" => "2026-12-31" }, response.parsed_body["after"])
    assert_equal 2, response.parsed_body["cancelled"].size
  end

  test "DELETE removes the holiday and answers with done" do
    travel_to(now) { delete christmas_path, headers: auth(:daniel) }
    assert_response :ok
    assert_equal "Holiday removed", response.parsed_body.dig("done", "title")
    refute CoachHoliday.exists?(coach_holidays(:daniel_christmas).id)
  end

  test "PATCH changes the dates" do
    travel_to(now) { patch christmas_path, params: { starts_on: "2026-12-24", ends_on: "2026-12-25" }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_equal "Holiday dates changed", response.parsed_body.dig("done", "title")
    assert_equal Date.new(2026, 12, 25), coach_holidays(:daniel_christmas).reload.ends_on
  end

  test "changed on another phone since the review: no lesson or money moves; read again, it does what the review says" do
    travel_to(now) do
      longer = { starts_on: "2026-12-24", ends_on: "2026-12-31" }
      read = lambda do
        get christmas_path("/change_preview"), params: longer, headers: auth(:daniel)
        body = response.parsed_body
        [ { seen_starts_on: body.dig("holiday", "starts_on"), seen_ends_on: body.dig("holiday", "ends_on") },
          body.slice("back", "cancelled") ]
      end
      seen, = read.call
      # On the other phone the holiday ends a day later.
      Holidays::Change.new(coach_holidays(:daniel_christmas), starts_on: Date.new(2026, 12, 24), ends_on: Date.new(2026, 12, 28), now: now).call
      booked = -> { [ Lesson, Cancellation, CreditUse, CardPayment, SeriesWeek, CoachHoliday, Notification ].map { |m| m.order(:id).map(&:attributes) } }
      assert_no_changes(booked) do
        patch christmas_path, params: longer.merge(seen), headers: auth(:daniel), as: :json
        assert_equal [ 409, "holiday_changed", "Nothing was done: you changed this on another phone or computer, after you opened it. The dates now: Thu 24 – Mon 28 Dec." ],
                     [ response.status, *response.parsed_body["error"].values_at("code", "message") ]
        delete christmas_path, params: seen, headers: auth(:daniel), as: :json
        assert_equal "holiday_changed", error_code
      end

      seen, said = read.call
      patch christmas_path, params: longer.merge(seen), headers: auth(:daniel), as: :json
      assert_response :ok
      assert_equal said, response.parsed_body.slice("back", "cancelled")
      assert_not_empty said["cancelled"]
      assert_equal Date.new(2026, 12, 31), coach_holidays(:daniel_christmas).reload.ends_on
      # Its answer lost, the same press again is no change on another phone.
      patch christmas_path, params: longer.merge(seen), headers: auth(:daniel), as: :json
      assert_response :ok
    end
  end

  test "DELETE again of a holiday that had started: gone, as one that hadn't, and the days past stay" do
    [ "2026-12-26 09:00", "2026-12-26 09:01", "2026-12-27 00:10" ].zip([ 200, 404, 404 ]) do |at, status|
      travel_to(t(at)) { delete christmas_path, headers: auth(:daniel) }
      assert_equal status, response.status, response.body
      assert_equal Date.new(2026, 12, 25), coach_holidays(:daniel_christmas).reload.ends_on
    end
    assert_equal "not_found", error_code
  end

  test "PATCH refuses a holiday that is over, bad dates and overlaps" do
    travel_to(now) { patch christmas_path, params: { starts_on: "2026-12-27", ends_on: "2026-12-24" }, headers: auth(:daniel), as: :json }
    assert_response :unprocessable_entity
    assert_equal "invalid_date", error_code
    travel_to(t("2026-12-28 09:00")) { delete christmas_path, headers: auth(:daniel) }
    assert_response :conflict
    assert_equal "holiday_over", error_code
    travel_to(now) { patch christmas_path, params: { starts_on: "2026-12-24" }, headers: auth(:daniel), as: :json }
    assert_response :bad_request
  end

  test "another coach's holiday, or no holiday, is 404" do
    travel_to(now) { delete "/api/v1/coach/holidays/#{coach_holidays(:mei_week).id}", headers: auth(:daniel) }
    assert_response :not_found
    assert CoachHoliday.exists?(coach_holidays(:mei_week).id)
    travel_to(now) { get "/api/v1/coach/holidays/not-an-id/change_preview", headers: auth(:daniel) }
    assert_response :not_found
  end

  # The holiday is on two of Daniel's devices, and the other removes it after this request has found it.
  test "removed on another device at the same moment: 404 with the reason, and nothing is written" do
    changes = Holidays::Change.method(:new)
    removed_first = lambda do |holiday, **options|
      changes.call(CoachHoliday.find(holiday.id), now: options[:now]).call if CoachHoliday.exists?(holiday.id)
      changes.call(holiday, **options)
    end
    travel_to(now) do
      Holidays::Change.stub(:new, removed_first) { patch christmas_path, params: { starts_on: "2026-12-24", ends_on: "2026-12-25" }, headers: auth(:daniel), as: :json }
    end
    assert_response :not_found
    assert_equal [ "not_found", "That holiday isn't in your schedule." ], response.parsed_body["error"].values_at("code", "message")
  end
end
