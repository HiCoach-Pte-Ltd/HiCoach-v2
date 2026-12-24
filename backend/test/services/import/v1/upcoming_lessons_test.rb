require "test_helper"
require "support/v1_database"

# Given the made-up v1 upcoming bookings (test/support/v1/upcoming.rb and weekly.rb), the lessons v2 holds after the import.
class Import::V1::UpcomingLessonsTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore.
  NOW = Time.utc(2027, 3, 1, 4)

  def import(**options) = travel_to(NOW) { Import::V1::Run.call(write: true, **options) }

  def where(name) = V1Import.find_by(v1_table: "bookings", v1_id: V1Database.id("booking-#{name}"))

  def lesson(name) = Lesson.find(where(name).v2_id)

  def series(name) = RecurringSeries.find(V1Import.find_by!(v1_table: "recurring_lessons", v1_id: V1Database.id("weekly-#{name}")).v2_id)

  def batch(person) = CreditBatch.find_by!(payer: moved(person), coach_profile: moved(:daniel).coach_profile)

  def credit_left(batch) = batch.minutes - CreditUse.where(credit_batch: batch, status: "reserved").sum(:minutes)

  test "an upcoming single lesson moves with its time, length, price and place" do
    import

    single = lesson(:lisa_single)
    assert_equal [ t("2027-03-03 11:00"), t("2027-03-03 12:00") ], [ single.starts_at, single.ends_at ]
    assert_equal [ "confirmed", "student_booking", 8000, 12 ], [ single.status, single.created_via, single.rate_cents, single.cancellation_window_hours ]
    assert_equal "Clementi Sports Hall, court 2", single.location_name
    assert_equal moved(:lisa), single.payer
    assert_equal moved(:daniel).coach_profile, single.coach_profile
    assert_equal 0, single.reserved_credit_minutes
    assert_nil single.recurring_series_id
  end

  test "a card lesson with no price in v1 moves as free: no card asked for, no credit used, nothing charged or paid" do
    v1 = Import::V1::Source.method(:rows)
    booking = V1Database.id("booking-lisa_single")
    free = lambda do |sql|
      v1.call(sql).each { |row| row["sub_total"] = "0.00" if sql == Import::V1::UpcomingLessons::BOOKINGS && row["id"] == booking }
    end
    report = Import::V1::Source.stub(:rows, free) { import }
    assert_match "free_in_old_app: 1", report.to_s

    single = lesson(:lisa_single)
    assert_equal [ 0, "confirmed" ], [ single.rate_cents, single.status ]
    travel_to(NOW) do
      give_credit(moved(:lisa), 600, coach_profile: single.coach_profile)
      Import::V1::FillForward.call(write: true)
    end
    assert_equal 0, single.reload.reserved_credit_minutes

    with_payments do
      # Two days before, and past the time a lesson with no card is cancelled.
      [ NOW, t("2027-03-02 11:05") ].each { |at| travel_to(at) { CardHoldsJob.perform_now } }
      assert_equal "confirmed", single.reload.status
      assert_not_includes Notification.where(kind: "lesson_card_missing").pluck(:lesson_id), single.id
      travel_to(t("2027-03-03 12:05")) do
        CardChargesJob.perform_now
        assert_equal "Free", Student::LessonPage.new(single.reload, moved(:lisa), now: Time.current).payment_line
      end
    end
    assert_equal "completed", single.status
    assert_empty single.card_payments
    assert_nil single.unpaid_charge
    assert_empty CoachEarning.where(lesson: single)
  end

  test "a card lesson with a price below zero in v1 gets the coach's rate, never a minus" do
    v1 = Import::V1::Source.method(:rows)
    minus = lambda do |sql|
      v1.call(sql).each { |row| row["sub_total"] = "-80.00" if sql == Import::V1::UpcomingLessons::BOOKINGS && row["id"] == V1Database.id("booking-lisa_single") }
    end
    report = Import::V1::Source.stub(:rows, minus) { import }

    assert_equal 8_000, lesson(:lisa_single).rate_cents
    assert_no_match "free_in_old_app", report.to_s
  end

  test "a week of a weekly lesson joins its series at the usual start v2 works out, so v2 never books that week again" do
    import

    week = lesson(:daniel_lisa_now)
    lisa = series(:daniel_lisa)
    assert_equal lisa, week.recurring_series
    assert_equal t("2027-03-02 10:00"), week.series_usual_starts_at
    assert_equal week.starts_at, V1Import.find_by!(v2_table: "lessons", v2_id: week.id).booked_for
    # 15 minutes late for the coach's travel time, and priced at S$140 for 105 minutes: still the usual week, at S$80 an hour.
    assert_equal [ t("2027-03-02 10:15"), t("2027-03-02 12:00"), 8000, 0 ], [ week.starts_at, week.ends_at, week.rate_cents, week.times_rescheduled ]
    assert_equal "series", week.created_via

    travel_to(NOW) { Series::Extend.new(lisa, now: Time.current).call }
    assert_equal 1, Lesson.where(recurring_series: lisa, series_usual_starts_at: t("2027-03-02 10:00")).count
    assert_equal 1, Lesson.where(recurring_series: lisa, series_usual_starts_at: t("2027-03-09 10:00")).count
  end

  test "a first week still waiting for the coach moves waiting, with its weekly lesson" do
    import

    first = lesson(:chloe_waiting_first)
    assert_equal "waiting_for_coach", first.status
    assert_nil V1Import.find_by!(v2_table: "lessons", v2_id: first.id).booked_for
    assert_equal series(:chloe_waiting), first.recurring_series
    assert_equal t("2027-03-04 18:30"), first.series_usual_starts_at
    # v1 priced the credit lesson at nothing: it takes the coach's rate.
    assert_equal 8000, first.rate_cents
  end

  test "a credit lesson reserves exactly its length, and each student's credit left is still v1's" do
    report = import

    chloe = batch(:chloe)
    assert_equal 60, lesson(:chloe_waiting_first).reserved_credit_minutes
    assert_equal [ 60 ], CreditUse.where(lesson: lesson(:chloe_waiting_first), status: "reserved").pluck(:minutes)
    assert_equal 180 + 60, chloe.minutes
    assert_equal 180, credit_left(chloe)
    # Tom's wallet is empty: a batch holds just the hour his lesson took, with the wallet's expiry.
    tom = batch(:tom)
    assert_equal [ 60, 0, Date.new(2030, 6, 1), "moved" ], [ tom.minutes, credit_left(tom), tom.expires_on, tom.source ]
    assert_nil tom.package_purchase_id
    assert_equal 1, report.tables["upcoming bookings"].notes["credit_batch_made_for_a_lesson"]
  end

  test "a weekly booking v1 kept no record of joins its series, and a second one in the same week comes in alone" do
    report = import

    assert_equal series(:daniel_lisa), lesson(:lisa_no_record).recurring_series
    assert_equal t("2027-03-09 10:00"), lesson(:lisa_no_record).series_usual_starts_at
    assert_nil lesson(:lisa_second_this_week).recurring_series_id
    assert_equal "student_booking", lesson(:lisa_second_this_week).created_via
    notes = report.tables["upcoming bookings"].notes
    assert_equal [ 2, 1 ], notes.values_at("weekly_booking_with_no_v1_record", "second_booking_in_one_week")
  end

  test "a week v1 moved to another day keeps its usual start, and shows as moved once" do
    import

    moved_week = lesson(:lisa_moved_week)
    assert_equal t("2027-03-16 10:00"), moved_week.series_usual_starts_at
    assert_equal t("2027-03-16 10:00"), moved_week.original_starts_at
    assert_equal [ t("2027-03-18 11:00"), 1 ], [ moved_week.starts_at, moved_week.times_rescheduled ]
  end

  test "a week v1 tried and could not book is skipped, so v2 does not book it at short notice" do
    import

    skipped = SeriesWeek.where(recurring_series: series(:daniel_priya))
    assert_equal [ [ t("2027-03-06 09:00"), "skipped", "coach_choice" ] ], skipped.pluck(:usual_starts_at, :status, :reason)
  end

  test "the ones settled by hand, and those of a switched-off or missing account, are left out and counted" do
    report = import

    { priya_credit: "credit_lesson_with_no_usable_wallet", lisa_pending_cancel: "cancellation_pending_in_v1", lisa_hot_slot: "hot_slot_open",
      lisa_weather: "weather_request_open", lisa_no_slots: "no_length", alex_upcoming: "account_switched_off",
      nora_lisa_upcoming: "coach_not_moved" }.each { |name, reason| assert_equal reason, where(name).skip_reason, name }
    # Ended this morning: not this step's. The past lessons step sets it aside.
    assert_equal "still_open_after_its_end", where(:lisa_this_morning).skip_reason
    upcoming = report.tables["upcoming bookings"]
    assert_equal 9, upcoming.written
    assert_equal upcoming.in_v1, upcoming.written + upcoming.skipped.values.sum
    assert_not CreditBatch.exists?(payer: users(:priya))
  end

  test "the report counts a lesson v1 took the money for that hasn't started: it was moved to a later time after the charge" do
    read = Import::V1::Source.method(:rows)
    charged = lambda do |sql|
      read.call(sql).each { _1["charged"] = true if sql == Import::V1::UpcomingLessons::BOOKINGS && _1["id"] == V1Database.id("booking-lisa_single") }
    end
    notes = Import::V1::Source.stub(:rows, charged) { import }.tables["upcoming bookings"].notes
    assert_equal [ 2, 1 ], notes.values_at("paid_in_old_app", "paid_in_old_app_and_not_started")
    assert lesson(:lisa_single).paid_in_old_app
  end

  test "a lesson v1 took the money for already says so, and is never paid for again: no credit, no card" do
    report = import
    paid = lesson(:lisa_under_way)
    assert_equal [ true, 1 ], [ paid.paid_in_old_app, report.tables["upcoming bookings"].notes["paid_in_old_app"] ]
    assert_nil lesson(:lisa_single).paid_in_old_app
    assert_nil report.tables["upcoming bookings"].notes["paid_in_old_app_and_not_started"], "it is under way"

    # Lisa has credit with Daniel, and her card has moved.
    lisa = moved(:lisa)
    travel_to(NOW) do
      lisa.update!(airwallex_customer_id: "cus_lisa")
      lisa.payment_cards.create!(consent_id: "cst_lisa", last4: "4242", expiry_month: 12, expiry_year: 2030)
      Credits::TopUp.call(CreditBatch.find_by!(source: "moved", payer: lisa, coach_profile: paid.coach_profile))
    end
    with_payments { travel_to(paid.ends_at + 1.minute) { CardChargesJob.perform_now } }

    assert_equal [ "completed", 0 ], paid.reload.values_at(:status, :reserved_credit_minutes)
    assert_empty CreditUse.where(lesson: paid)
    assert_empty CardPayment.where(lesson: paid)
    assert_not UnpaidCharge.exists?(lesson: paid)
    assert_not CoachEarning.exists?(lesson: paid)
  end

  test "each moved lesson has its first history line, for the admin panel" do
    import

    event = LessonEvent.find_by!(lesson: lesson(:lisa_single))
    assert_equal [ "made", moved(:lisa).id ], [ event.kind, event.user_id ]
    assert_equal({ "status" => "confirmed", "created_via" => "student_booking" }, event.data)
  end

  test "moved credit of somebody who never was in v1, such as the store reviewers' student, doesn't stop the run" do
    reviewer = User.create!(name: "Sam", email: "student@app-review.example", password: "old-password-1", roles: %w[student])
    theirs = CreditBatch.create!(payer: reviewer, coach_profile: coach_profiles(:daniel), sport: sports(:tennis),
                                 source: "moved", minutes: 480, expires_on: 1.year.from_now.to_date, added_at: Time.current)

    import

    assert_equal 480, theirs.reload.minutes
  end

  test "the run stops, and writes nothing, when a moved student's credit left is one minute off v1's" do
    off_by_one = Object.new
    def off_by_one.call(_report) = CreditBatch.where(source: "moved").limit(1).update_all("minutes = minutes + 1")
    steps = [ Import::V1::People.new(test_accounts: Import::V1::People::TEST_ACCOUNTS), Import::V1::Coaches.new, Import::V1::Students.new,
              Import::V1::Credit.new, Import::V1::WeeklyLessons.new, off_by_one, Import::V1::UpcomingLessons.new ]

    error = assert_raises(Import::V1::Run::Stopped) { import(steps:) }
    assert_match "CreditCheckFailed", error.message
    assert_not V1Import.exists?
    assert_not CreditBatch.where(source: "moved").exists?
  end
end
