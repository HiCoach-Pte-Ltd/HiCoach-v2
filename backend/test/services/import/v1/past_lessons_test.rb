require "test_helper"
require "support/v1_database"

# Given the made-up v1 past bookings and demerits (test/support/v1/past.rb), what v2 holds after the import.
class Import::V1::PastLessonsTest < ActiveSupport::TestCase
  include V1Database::Connected

  # Monday 1 Mar 2027, noon in Singapore.
  NOW = Time.utc(2027, 3, 1, 4)

  def import(**options) = travel_to(NOW) { Import::V1::Run.call(write: true, **options) }

  def where(name, table = "bookings", prefix = "booking") = V1Import.find_by!(v1_table: table, v1_id: V1Database.id("#{prefix}-#{name}"))

  def lesson(name) = Lesson.find(where(name).v2_id)

  def cancellation(name) = Cancellation.find_by!(lesson: lesson(name))

  def series(name) = RecurringSeries.find(where(name, "recurring_lessons", "weekly").v2_id)

  test "a finished lesson moves as history, with its time, price and place, and no credit rows" do
    import

    finished = lesson(:lisa_finished)
    assert_equal [ "completed", t("2027-02-10 11:00"), t("2027-02-10 12:00"), 8000 ], [ finished.status, finished.starts_at, finished.ends_at, finished.rate_cents ]
    assert_equal "Kallang Tennis Hub, court 5", finished.location_name
    assert_equal moved(:lisa), finished.payer
    assert_equal 0, finished.reserved_credit_minutes
    assert_not CreditUse.exists?(lesson: finished)
    assert_equal "made", LessonEvent.find_by!(lesson: finished).kind
  end

  test "a moved lesson says whether the old app was paid for it" do
    import

    paid = ->(name) { lesson(name).paid_in_old_app }
    assert_equal true, paid.(:lisa_finished), "v1 holds a charge that went through"
    assert_equal true, paid.(:finished_by_credit), "booked with package credit"
    assert_equal false, paid.(:finished_charge_failed), "its only charge failed"
    assert_equal true, paid.(:lisa_cancelled_late), "a late cancellation v1 charged"
    assert_nil paid.(:coach_cancelled_early), "cancelled and only ever held: nothing to say"
    assert_nil paid.(:lisa_refund_waiting), "v1 still owed a refund: the v1 copy is the record"

    lisa = moved(:lisa)
    assert_equal "Paid in the old app", Student::PaymentLine.new(lesson(:lisa_finished), lisa).call
    assert_equal "Not paid in the old app", Student::PaymentLine.new(lesson(:finished_charge_failed), lisa).call
    assert_equal "Cancelled, paid in the old app", Student::PaymentLine.new(lesson(:lisa_cancelled_late), lisa).short
    coach_line = Coach::LessonDetails.new(lesson(:finished_charge_failed).coach_profile, lesson(:finished_charge_failed), now: NOW).call.dig(:payment, :line)
    assert_equal "Not paid in the old app", coach_line
  end

  test "a lesson paid with credit in the old app says the credit it used or got back, and no balance" do
    import

    lisa = moved(:lisa)
    said = ->(name) { Student::PaymentLine.new(lesson(name), lisa) }
    coach_says = ->(name) { Coach::LessonDetails.new(lesson(name).coach_profile, lesson(name), now: NOW).call.dig(:payment, :line) }
    { finished_by_credit: [ "1 credit used", "1 credit used" ], late_no_credits: [ "1 credit used", "Cancelled. 1 credit used" ],
      rain_given_back: [ "1 credit refunded", "Cancelled. 1 credit refunded" ] }.each do |name, (line, short)|
      assert_equal [ line, short, line ], [ said.(name).call, said.(name).short, coach_says.(name) ], name
      assert_not CreditUse.exists?(lesson: lesson(name)), name
    end
    assert_equal [ "Cancelled" ] * 3, %i[late_given_back late_no_text late_other_text].map { said.(_1).short },
                 "another length than the lesson's, nothing or something else says nothing of credit"
  end

  test "a finished week of a weekly lesson joins its series" do
    import

    first = lesson(:daniel_lisa_first)
    assert_equal series(:daniel_lisa), first.recurring_series
    assert_equal [ t("2027-01-05 10:00"), "series", 0 ], [ first.series_usual_starts_at, first.created_via, first.times_rescheduled ]
  end

  test "a cancellation is recorded under who cancelled, late when it came inside v1's window" do
    import

    late = cancellation(:lisa_cancelled_late)
    assert_equal [ "student", true, moved(:lisa), Time.utc(2027, 2, 12, 0) ], [ late.reason, late.inside_window, late.cancelled_by, late.cancelled_at ]
    early = cancellation(:coach_cancelled_early)
    assert_equal [ "coach", false, moved(:daniel) ], [ early.reason, early.inside_window, early.cancelled_by ]
    assert_equal "cancelled", lesson(:lisa_cancelled_late).status
    assert_equal %w[made cancelled], LessonEvent.where(lesson: lesson(:lisa_cancelled_late)).in_order.pluck(:kind)
  end

  test "a student's late cancellation is late, and can be given back, only where v1's own record says it was paid for" do
    report = import

    { lisa_cancelled_late: [ true, true ], late_not_charged: [ false, nil ], late_charge_failed: [ false, nil ],
      late_no_credits: [ true, true ], late_given_back: [ false, nil ], late_no_text: [ false, nil ], late_other_text: [ false, nil ],
      early_no_credits: [ false, true ], rain_no_credits: [ true, true ], rain_given_back: [ false, nil ] }.each do |name, (late, paid)|
      assert_equal [ "student", late, paid ], [ cancellation(name).reason, cancellation(name).inside_window, lesson(name).paid_in_old_app ], name
      assert_equal late, cancellation(name).waivable?(now: NOW - 7.days), name
    end
    assert cancellation(:coach_cancelled_late).inside_window
    assert_equal({ "cancelled_on_credit_given_back" => 2, "cancelled_on_credit_no_credits" => 3, "cancelled_on_credit_no_text" => 1,
                   "cancelled_on_credit_other_text" => 1, "full_charge_flag_with_no_charge" => 1 },
                 report.tables["past bookings"].notes.select { |note, _| note.start_with?("cancelled_on_credit", "full_charge") })
  end

  test "a request the coach never answered is one that was never booked, and stays out of History" do
    import

    assert_equal [ "no_answer_from_coach", false ], cancellation(:never_answered).then { [ _1.reason, _1.inside_window ] }
    history = Student::History.past_lessons(Lesson.where(payer: moved(:lisa)), NOW)
    assert_not_includes history, lesson(:never_answered)
    assert_includes history, lesson(:lisa_finished)
    assert_includes history, lesson(:lisa_cancelled_late)
  end

  test "a weather cancellation goes under who cancelled with a note, so no credit is given for it again" do
    import

    rained = cancellation(:rained_off)
    assert_equal "student", rained.reason
    assert_match "Weather", rained.note
    assert_not CreditBatch.where.not(source: "moved").exists?
  end

  test "a v1 card failure is never a failed hold, and never late" do
    import

    failed = cancellation(:card_failed)
    assert_equal [ "student", false, nil ], [ failed.reason, failed.inside_window, failed.cancelled_by_id ]
    assert_match "card failed", failed.note
    assert_not Cancellation.exists?(reason: "failed_hold")
  end

  test "a cancelled week still to come keeps its place, so v2 does not book that week again" do
    import

    priya = series(:daniel_priya)
    week = lesson(:priya_cancelled_week)
    assert_equal [ priya, t("2027-03-13 09:00"), "cancelled" ], [ week.recurring_series, week.series_usual_starts_at, week.status ]

    travel_to(NOW) { Series::Extend.new(priya, now: Time.current).call }
    assert_equal [ week ], Lesson.where(recurring_series: priya, series_usual_starts_at: t("2027-03-13 09:00")).to_a
    assert Lesson.exists?(recurring_series: priya, series_usual_starts_at: t("2027-03-20 09:00"), status: "confirmed")
  end

  test "moving past lessons charges nobody, pays no coach and changes nobody's credit" do
    assert_no_difference [ "CardPayment.count", "UnpaidCharge.count", "CoachEarning.count" ] do
      import
    end

    travel_to(NOW) { assert_empty Payments::Charge.cancellations_owed }
    lisa = CreditBatch.find_by!(payer: moved(:lisa), coach_profile: moved(:daniel).coach_profile)
    assert_equal 350, lisa.minutes - CreditUse.where(credit_batch: lisa, status: "reserved").sum(:minutes)
  end

  test "the ones v1 never finished, refunded by hand or tied to a closed account are left out and counted" do
    report = import

    { refunded: "refunded_by_hand", lisa_this_morning: "still_open_after_its_end", closed_student: "closed_account_in_v1",
      no_start: "no_start_time", nora_finished: "coach_not_moved", moved_day_first: "no_length", daniel_lisa: "unpaid_checkout" }
      .each { |name, reason| assert_equal reason, where(name).skip_reason, name }
    past = report.tables["past bookings"]
    assert_equal past.in_v1, past.written + past.skipped.values.sum
    assert_equal 1, past.notes["waiting_for_a_refund_in_v1"]
  end

  test "only the penalty points v2 still counts are carried, one for each lesson" do
    report = import

    daniel = PenaltyPoint.where(coach_profile: moved(:daniel).coach_profile)
    assert_equal [ [ "added_by_staff", nil ], [ "added_by_staff", nil ], [ "cancelled_within_24_hours", lesson(:coach_cancelled_late).id ] ], daniel.order(:given_at).pluck(:reason, :lesson_id)
    assert_equal where(:daniel_late, "demerits", "demerit").v2_id, where(:daniel_late_again, "demerits", "demerit").v2_id
    assert_not PenaltyPoint.exists?(coach_profile: moved(:maya).coach_profile)
    demerits = report.tables["demerits"]
    assert_equal({ "coach_not_moved" => 1, "no_longer_counted" => 2, "not_a_coach_point" => 1 }, demerits.skipped)
    assert_equal({ "second_point_for_one_lesson" => 1 }, demerits.joined)
    assert_equal 3, demerits.written
  end

  test "staff can remove a penalty point that came from v1" do
    import

    PenaltyPoint.where(coach_profile: moved(:daniel).coach_profile).find_each do |point|
      Admin::PenaltyPoints.new(point.coach_profile, by: moved(:maya), now: NOW).remove!(point, "Agreed with the coach")
      assert point.reload.removed?
    end
  end
end
