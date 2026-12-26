require "test_helper"

# The coach sets a holiday for one student in the app, and changes or removes it (spec, "A coach's
# holiday for one student", Joshua, 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her
# daughter Chloe's Saturday 11:00 am lessons with Daniel, and tells him Chloe is away Sat 19 Dec to
# Sat 9 Jan.
class CoachStudentHolidaysApiTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/coach/student_holidays".freeze

  def now = t("2026-12-12 08:45")
  def chloe = learners(:chloe)
  def dates = { learner_id: chloe.id, starts_on: "2026-12-19", ends_on: "2027-01-09" }
  def body = response.parsed_body

  def as_coach(method, path, params = {}, coach: :daniel)
    travel_to(now) { send(method, path, params: params, headers: auth(coach), as: method == :get ? nil : :json) }
  end

  test "the review says what the holiday cancels, in Daniel's words, and changes nothing" do
    assert_no_difference([ "StudentHoliday.count", "Cancellation.count", "Notification.count" ]) do
      as_coach(:get, "#{PATH}/preview", dates)
    end
    assert_response :ok
    assert_equal [ "Chloe's holiday, Sat 19 Dec – Sat 9 Jan", "Lisa is told.", nil, "Set holiday" ],
                 body.values_at("title", "told_line", "waive", "button")
    assert_equal [ [ "Sat 19 Dec, 11:00 am", "Cancelled. Nothing is charged. 1 h of credit goes back to Lisa's credits." ],
                   [ "Sat 2 Jan, 11:00 am", "Cancelled. Nothing is charged. 1 h of credit goes back to Lisa's credits." ],
                   [ "Sat 9 Jan, 11:00 am", "No lesson that week." ] ], body["lines"].map { _1.values_at("title", "detail") }
    assert_equal [ "Chloe's weekly lesson starts again on Sat 16 Jan." ], body["resume_lines"]
  end

  test "a late lesson shows its charge and the switch" do
    as_coach(:get, "#{PATH}/preview", dates.merge(starts_on: "2026-12-12", ends_on: "2026-12-12"))
    assert_equal [ "Cancelled. It's inside your cancellation window, so Lisa's 1 h of credit for the lesson is used.", true ],
                 body["lines"].sole.values_at("detail", "charged")
    assert_equal({ "label" => "Waive the late charges", "detail" => "Lisa is still charged and gets each lesson back as credit with you." },
                 body["waive"])
  end

  test "setting it with the switch on waives the late lesson, and the list shows it" do
    as_coach(:post, PATH, dates.merge(starts_on: "2026-12-12", ends_on: "2026-12-13", waive: true))
    assert_response :created
    holiday = StudentHoliday.sole
    assert_equal [ coach_profiles(:daniel), 60 ], [ holiday.coach_profile, lessons(:chloe_today).reload.cancellation.waived_minutes ]
    assert_equal "Chloe's holiday, Sat 12 – Sun 13 Dec, is set. Lisa has been told.", body["notice"]
    assert_equal [ holiday.id, "Chloe", "Sat 12 – Sun 13 Dec" ], body["holiday"].values_at("id", "learner_name", "dates")

    assert_same_when_sent_again(at: now + 1.minute)
    # The late charge was waived, so asking for the holiday without it is something else.
    as_coach(:post, PATH, dates.merge(starts_on: "2026-12-12", ends_on: "2026-12-13", waive: false))
    assert_response :conflict

    as_coach(:get, PATH)
    assert_equal [ holiday.id ], body["holidays"].map { _1["id"] }
  end

  test "removing asks first, then brings the weeks back" do
    as_coach(:post, PATH, dates)
    id = body.dig("holiday", "id")
    as_coach(:get, "#{PATH}/#{id}/change_preview")
    assert_equal [ "Remove Chloe's holiday?", "Lisa is told.", "Remove holiday" ], body.values_at("title", "told_line", "button")
    assert_equal [ "Back on." ] * 3, body["lines"].map { _1["detail"] }

    as_coach(:delete, "#{PATH}/#{id}")
    assert_response :ok
    assert_equal [ nil, "The holiday is removed. 3 lessons are back on. Lisa has been told." ], body.values_at("holiday", "notice")
    assert_equal "confirmed", lessons(:chloe_dec_19).reload.status
  end

  test "one that had started, removed again: gone, as one that hadn't" do
    as_coach(:post, PATH, dates)
    id = body.dig("holiday", "id")
    travel_to(t("2026-12-21 09:00")) { delete "#{PATH}/#{id}", headers: auth(:daniel), as: :json }
    assert_equal "The holiday has ended. 2 lessons are back on. Lisa has been told.", body["notice"]
    travel_to(t("2026-12-21 09:01")) { delete "#{PATH}/#{id}", headers: auth(:daniel), as: :json }
    assert_response :not_found
    assert_equal "not_found", body.dig("error", "code")
    assert_equal Date.new(2026, 12, 20), StudentHoliday.sole.ends_on
  end

  test "changing the dates asks first, then changes them" do
    as_coach(:post, PATH, dates)
    id = body.dig("holiday", "id")
    as_coach(:get, "#{PATH}/#{id}/change_preview", { starts_on: "2026-12-19", ends_on: "2026-12-26" })
    assert_equal [ "Change Chloe's holiday?", [ "From Sat 19 Dec – Sat 9 Jan to Sat 19 – Sat 26 Dec." ] ], body.values_at("title", "intro_lines")
    as_coach(:patch, "#{PATH}/#{id}", { starts_on: "2026-12-19", ends_on: "2026-12-26" })
    assert_equal "The holiday is now Sat 19 – Sat 26 Dec. 2 lessons are back on. Lisa has been told.", body["notice"]
    assert_equal "2026-12-26", body.dig("holiday", "ends_on")
    assert_same_when_sent_again(at: now + 1.minute, except: [ "notice" ])
    assert_equal "The holiday is now Sat 19 – Sat 26 Dec. Lisa has been told.", body["notice"]
  end

  # The day added has Chloe's lesson of today, inside the window. The first press decides about its charge.
  { "without the waiver, then with it" => [ false, nil, "The holiday has these dates already, and the late charges weren't waived. You can waive a late lesson on its own page." ],
    "with the waiver, then without it" => [ true, 60, "The holiday has these dates already, and the late charges are waived." ]
  }.each do |how, (first, waived, says)|
    test "the same new dates sent again, #{how}: it says what is true, and nothing changes" do
      as_coach(:post, PATH, dates)
      id = body.dig("holiday", "id")
      longer = { starts_on: "2026-12-12", ends_on: "2027-01-09" }
      as_coach(:patch, "#{PATH}/#{id}", longer.merge(waive: first))
      assert_response :ok
      late = -> { lessons(:chloe_today).reload.cancellation.attributes }
      assert_equal [ true, waived ], [ lessons(:chloe_today).reload.cancellation.charged?, late.call["waived_minutes"] ]
      assert_same_when_sent_again(at: now + 1.minute)

      assert_no_changes -> { [ late.call, CreditBatch.count, Notification.count, StudentHoliday.find(id).attributes ] } do
        as_coach(:patch, "#{PATH}/#{id}", longer.merge(waive: !first))
      end
      assert_equal [ 409, "holiday_changed", says ], [ response.status, *body["error"].values_at("code", "message") ]
    end
  end

  test "a late lesson the coach waived by hand since: the same dates sent again are answered as before, with the waiver or without" do
    as_coach(:post, PATH, dates)
    id = body.dig("holiday", "id")
    longer = { starts_on: "2026-12-12", ends_on: "2027-01-09" }
    as_coach(:patch, "#{PATH}/#{id}", longer.merge(waive: false))
    travel_to(now + 1.minute) { Waivers::Set.new(coach_profiles(:daniel), lessons(:chloe_today), minutes: 60, now: Time.current).call }
    [ false, true ].each do |waive|
      as_coach(:patch, "#{PATH}/#{id}", longer.merge(waive: waive))
      assert_response :ok, waive.to_s
    end
  end

  test "a later change that cancels nothing late, sent again: an earlier waiver doesn't stand in its way" do
    as_coach(:post, PATH, dates.merge(starts_on: "2026-12-12", ends_on: "2026-12-13", waive: true))
    id = body.dig("holiday", "id")
    travel_to(now + 1.minute) { patch "#{PATH}/#{id}", params: { starts_on: "2026-12-12", ends_on: "2026-12-20", waive: false }, headers: auth(:daniel), as: :json }
    assert_response :ok
    assert_same_when_sent_again(at: now + 2.minutes)
    # Nothing late to waive: with the switch on it is the same request.
    as_coach(:patch, "#{PATH}/#{id}", { starts_on: "2026-12-12", ends_on: "2026-12-20", waive: true })
    assert_response :ok
  end

  test "changed by Lisa since the review: nothing moves, today's late lesson is not charged; read again, it does what the review says" do
    as_coach(:post, PATH, dates)
    id = body.dig("holiday", "id")
    longer = { starts_on: "2026-12-12", ends_on: "2026-12-26" }
    as_coach(:get, "#{PATH}/#{id}/change_preview", longer)
    seen = body.slice("seen_starts_on", "seen_ends_on")
    assert_equal %w[2026-12-19 2027-01-09], seen.values
    travel_to(now) { StudentHolidays::Change.new(StudentHoliday.find(id), by: users(:lisa), now: now, dates: [ Date.new(2026, 12, 19), Date.new(2027, 1, 2) ]).call }

    moved = -> { [ Lesson, Cancellation, CreditUse, CardPayment, SeriesWeek, StudentHoliday, Notification ].map { |m| m.order(:id).map(&:attributes) } }
    assert_no_changes(moved) do
      as_coach(:patch, "#{PATH}/#{id}", longer.merge(seen, waive: false))
      assert_equal [ 409, "holiday_changed", "Nothing was done: somebody changed this, after you opened it. The dates now: Sat 19 Dec – Sat 2 Jan." ],
                   [ response.status, *body["error"].values_at("code", "message") ]
      as_coach(:delete, "#{PATH}/#{id}", seen)
      assert_equal "holiday_changed", body.dig("error", "code")
    end

    as_coach(:get, "#{PATH}/#{id}/change_preview", longer)
    assert_equal [ [ "Sat 12 Dec, 11:00 am", true ] ], body["lines"].select { _1["charged"] }.map { _1.values_at("title", "charged") }
    as_coach(:patch, "#{PATH}/#{id}", longer.merge(body.slice("seen_starts_on", "seen_ends_on"), waive: false))
    assert_response :ok
    assert_equal [ "cancelled", true, "confirmed" ],
                 [ lessons(:chloe_today).reload.status, lessons(:chloe_today).cancellation.charged?, lessons(:chloe_jan_2).reload.status ]
  end

  test "only Daniel's students and his own holidays for them" do
    as_coach(:get, "#{PATH}/preview", dates, coach: :other_coach)
    assert_response :not_found
    assert_equal "That student hasn't booked with you.", body.dig("error", "message")

    as_coach(:post, PATH, dates)
    id = body.dig("holiday", "id")
    as_coach(:delete, "#{PATH}/#{id}", {}, coach: :other_coach)
    assert_response :not_found
    own = StudentHolidays::Set.new(users(:lisa), learners: [ chloe ], starts_on: Date.new(2027, 2, 1), ends_on: Date.new(2027, 2, 2), now: now).call.sole
    as_coach(:delete, "#{PATH}/#{own.id}")
    assert_response :not_found
    assert StudentHoliday.exists?(own.id)
  end

  test "a holiday that overlaps one already covering Chloe is refused" do
    as_coach(:post, PATH, dates)
    as_coach(:post, PATH, dates.merge(starts_on: "2027-01-09", ends_on: "2027-01-10"))
    assert_response :conflict
    assert_equal "Chloe already has a holiday in those dates.", body.dig("error", "message")
  end

  # Lisa removes it on her phone after Daniel's request has found it.
  test "removed by the family at the same moment: 404 with the reason" do
    as_coach(:post, PATH, dates)
    holiday = StudentHoliday.sole
    changes = StudentHolidays::Change.method(:new)
    removed_first = lambda do |found, **options|
      changes.call(StudentHoliday.find(found.id), by: users(:lisa), now: options[:now], dates: nil).call if StudentHoliday.exists?(found.id)
      changes.call(found, **options)
    end
    StudentHolidays::Change.stub(:new, removed_first) { as_coach(:delete, "#{PATH}/#{holiday.id}") }
    assert_response :not_found
    assert_equal [ "not_found", "That holiday isn't in your schedule." ], body["error"].values_at("code", "message")
  end
end
