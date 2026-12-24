require "test_helper"

# Sarah's lesson with Daniel on Tue 15 Dec, 10 am, had its S$80 held. Her bank drops the hold the
# afternoon before, after the deadline (Mon 14 Dec, 10 am), and the card is declined.
class PaymentsLostHoldTest < ActiveJob::TestCase
  include ExampleMatching

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def booked = @booked ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
  def holds_at(time) = travel_to(t(time)) { CardHoldsJob.perform_now }
  def charges_at(time) = travel_to(t(time)) { CardChargesJob.perform_now }
  def waiting_at(time) = travel_to(t(time)) { Coach::Requests.waiting_lost_holds(daniel).count }

  def drop_hold(fake, at:)
    payment = booked.card_payments.find_by!(status: "held")
    fake.intent_becomes(payment.intent_id, "CANCELLED")
    Payments::Sync.new(payment, now: t(at)).call
  end

  def lose_hold(fake, at: "2026-12-14 15:00")
    give_card(sarah)
    booked
    holds_at("2026-12-12 08:45")
    drop_hold(fake, at: at)
    fake.decline_with = "issuer_declined"
    travel_to(t(at) + 5.minutes) { CardHoldsJob.perform_now }
  end

  def answer(teach, at: "2026-12-14 16:00")
    travel_to(t(at)) { Payments::AnswerLostHold.new(booked, teach: teach, by: daniel.user, now: Time.current).call }
  end

  test "the lesson stays, both are told once, and the declined card isn't tried every run" do
    with_payments do |fake|
      lose_hold(fake)
      holds_at("2026-12-14 15:10")
      assert_equal "confirmed", booked.reload.status
      assert booked.lost_hold.waiting?
      assert_equal %w[failed released], booked.card_payments.pluck(:status).sort
      told = Notification.where(kind: "lesson_hold_lost", lesson: booked)
      assert_equal [ sarah, daniel.user ].map(&:id).sort, told.map(&:user_id).sort
      assert_equal 8000, told.first.data["amount_cents"]
      assert_equal 1, waiting_at("2026-12-14 15:10")

      # Sarah's lesson in the app: its alert, with "Fix the payment" opening the approval screen.
      now = t("2026-12-14 15:10")
      screen = Student::App::LessonScreen.new(Student::LessonPage.new(booked, sarah, now: now), sarah, now: now).call
      assert_equal 1, screen[:alerts].size
      assert_equal({ label: "Fix the payment", api_path: "/api/v1/student/payments/lessons/#{booked.id}" }, screen[:approve])
      assert_matches_example "student_lesson_approve.json", JSON.parse(screen.to_json)
    end
  end

  test "a hold lost before the deadline still cancels the lesson when the card is declined" do
    with_payments do |fake|
      lose_hold(fake, at: "2026-12-14 09:00")
      assert_equal [ "cancelled", "failed_hold" ], [ booked.reload.status, booked.cancellation.reason ]
      assert_nil booked.lost_hold
    end
  end

  test "a hold dropped after the deadline that can be placed again asks nobody" do
    give_card(sarah)
    booked
    with_payments do |fake|
      holds_at("2026-12-12 08:45")
      drop_hold(fake, at: "2026-12-14 15:00")
      holds_at("2026-12-14 15:05")
      assert_equal %w[held released], booked.card_payments.pluck(:status).sort
      assert_nil booked.reload.lost_hold
    end
  end

  test "a new card is held within a run, and the coach no longer has to choose" do
    with_payments do |fake|
      lose_hold(fake)
      fake.decline_with = nil
      sarah.payment_cards.active.each { _1.update!(status: "replaced") }
      give_card(sarah)
      holds_at("2026-12-14 15:30")
      assert_equal 1, booked.card_payments.where(status: "held").count
      assert_equal 0, waiting_at("2026-12-14 15:30")
      assert_nil booked.reload.lost_hold
      assert_raises(Requests::Refused) { answer(false) }
      assert_equal "confirmed", booked.reload.status

      # Losing that one too asks again.
      drop_hold(fake, at: "2026-12-14 18:00")
      fake.decline_with = "issuer_declined"
      holds_at("2026-12-14 18:05")
      assert booked.reload.lost_hold.waiting?
      assert_equal 4, Notification.where(kind: "lesson_hold_lost", lesson: booked).count
    end
  end

  test "called off: cancelled as a failed hold, free, with no penalty point, and only the payer is told" do
    with_payments do |fake|
      lose_hold(fake)
      assert_no_difference(-> { PenaltyPoint.count }) { answer(false) }
      cancellation = booked.reload.cancellation
      assert_equal [ "cancelled", "failed_hold", daniel.user, false ],
                   [ booked.status, cancellation.reason, cancellation.cancelled_by, cancellation.charged? ]
      note = Notification.where(kind: "lesson_hold_failed", lesson: booked).sole
      assert_equal [ sarah, true ], [ note.user, note.data["card_failed"] ]
      charges_at("2026-12-15 11:05")
      assert_nil booked.unpaid_charge
      refused = assert_raises(Requests::Refused) { answer(true, at: "2026-12-14 17:00") }
      assert_equal "not_waiting", refused.code
      assert_includes refused.message, "it's cancelled"
    end
  end

  test "called off while the bank may have let the money be taken: the payer reads that it is still checked, as on the page" do
    with_payments do |fake|
      lose_hold(fake)
      fake.decline_with = nil
      intent = travel_to(t("2026-12-14 15:30")) { Payments::Approval.new(booked.reload, sarah, now: Time.current).start.fetch(:intent_id) }
      fake.intent_becomes(intent, "SUCCEEDED")
      answer(false)
      note = Notification.where(kind: "lesson_hold_failed", lesson: booked).sole
      assert_equal "We couldn't hold the payment for your lesson with Daniel on Tue 15 Dec, 10:00 am, so it's cancelled. " \
                   "HiCoach is still checking the payment. You can book it again.", note.body
      assert_equal "This lesson was cancelled because the payment for it couldn't be held. HiCoach is still checking the payment.",
                   Student::LessonPage.new(Lesson.find(booked.id), sarah, now: t("2026-12-14 16:01")).intro
    end
  end

  def cancel(at: "2026-12-14 16:00") = Lessons::CancelByCoach.new(daniel, booked, reason: "other", scope: "this_lesson", now: t(at)).call
  def holiday(at: "2026-12-14 16:00") = Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 15), ends_on: Date.new(2026, 12, 15), now: t(at)).call
  def sheet(at: "2026-12-14 16:00") = Coach::CancellationPreview.new(daniel, booked, reason: "other", scope: "this_lesson", now: t(at)).call.to_json

  test "while the coach is asked, Cancel costs no point either, and nothing is charged" do
    with_payments do |fake|
      lose_hold(fake)
      travel_to(t("2026-12-14 16:00")) do
        assert_no_match(/penalty point/, sheet)
        assert_no_difference(-> { PenaltyPoint.count }) { cancel }
      end
      assert_equal [ "coach", false ], [ booked.reload.cancellation.reason, booked.cancellation.charged? ]
      charges_at("2026-12-15 11:05")
      assert_equal [ 0, 0 ], [ UnpaidCharge.where(lesson: booked).count, CoachEarning.where(lesson: booked).count ]
    end
  end

  test "a holiday over it costs no point either" do
    with_payments do |fake|
      lose_hold(fake)
      travel_to(t("2026-12-14 16:00")) { assert_no_difference(-> { PenaltyPoint.where(lesson: booked).count }) { holiday } }
      assert_equal "coach_holiday", booked.reload.cancellation.reason
    end
  end

  test "once the coach said Teach it, Cancel costs the point" do
    with_payments do |fake|
      lose_hold(fake)
      answer(true, at: "2026-12-14 15:30")
      travel_to(t("2026-12-14 16:00")) do
        assert_match(/You get 1 penalty point/, sheet)
        assert_difference(-> { PenaltyPoint.where(lesson: booked).count }, 1) { cancel }
      end
    end
  end

  test "once the coach said Teach it, a holiday costs the point" do
    with_payments do |fake|
      lose_hold(fake)
      answer(true, at: "2026-12-14 15:30")
      travel_to(t("2026-12-14 16:00")) { assert_difference(-> { PenaltyPoint.where(lesson: booked).count }, 1) { holiday } }
    end
  end

  # booked as the first week of a weekly lesson.
  def weekly
    booked
    series = recurring_series(:ravi_mondays).dup
    series.update!(learner: booked.learner, payer: sarah, weekday: 2, start_minute: 600, starts_on: Date.new(2026, 12, 15))
    booked.update!(recurring_series: series, series_usual_starts_at: booked.starts_at)
    series
  end

  def skip_week(series) = Coach::SeriesWeekSkip.new(daniel, series, dates: %w[2026-12-15 2026-12-22], now: t("2026-12-14 16:00")).call

  test "while the coach is asked, skipping that week costs no point either" do
    with_payments do |fake|
      series = weekly
      lose_hold(fake)
      travel_to(t("2026-12-14 16:00")) do
        assert_no_difference(-> { PenaltyPoint.count }) { assert_no_match(/penalty point/, skip_week(series)[:line]) }
      end
      assert_equal "cancelled", booked.reload.status
    end
  end

  test "once the coach said Teach it, skipping that week costs the point" do
    with_payments do |fake|
      series = weekly
      lose_hold(fake)
      answer(true, at: "2026-12-14 15:30")
      travel_to(t("2026-12-14 16:00")) do
        assert_difference(-> { PenaltyPoint.where(lesson: booked).count }, 1) { assert_match(/1 penalty point/, skip_week(series)[:line]) }
      end
    end
  end

  test "once a new card holds the money, Cancel costs the point again" do
    with_payments do |fake|
      lose_hold(fake)
      fake.decline_with = nil
      sarah.payment_cards.active.each { _1.update!(status: "replaced") }
      give_card(sarah)
      holds_at("2026-12-14 15:30")
      travel_to(t("2026-12-14 16:00")) { assert_difference(-> { PenaltyPoint.where(lesson: booked).count }, 1) { cancel } }
    end
  end

  test "taught: the card is tried again at the end and the coach is paid" do
    with_payments do |fake|
      lose_hold(fake)
      answer(true)
      assert_equal 0, waiting_at("2026-12-14 16:05")
      holds_at("2026-12-14 20:00")
      assert_equal "confirmed", booked.reload.status
      fake.decline_with = nil
      charges_at("2026-12-15 11:05")
      assert_equal "completed", booked.reload.status
      assert_equal 1, fake.captured.size
      assert_equal 1, CoachEarning.where(lesson: booked).count
    end
  end

  test "taught, then moved to a later week: the old answer is forgotten" do
    with_payments do |fake|
      lose_hold(fake)
      answer(true)
      holds_at("2026-12-14 16:05")
      assert_equal "teaching", booked.reload.lost_hold.status
      booked.update!(starts_at: t("2026-12-29 10:00"), ends_at: t("2026-12-29 11:00"))
      holds_at("2026-12-14 16:10")
      assert_nil booked.reload.lost_hold
      assert_equal "confirmed", booked.status
    end
  end

  test "no answer: the lesson stays on, can't be called off once it starts, and is unpaid if the card fails" do
    with_payments do |fake|
      lose_hold(fake)
      holds_at("2026-12-15 10:05")
      assert_raises(Requests::Refused) { answer(false, at: "2026-12-15 10:05") }
      charges_at("2026-12-15 11:05")
      assert_equal "completed", booked.reload.status
      assert_equal [ sarah, 8000, "issuer_declined" ], booked.unpaid_charge.then { [ _1.payer, _1.amount_cents, _1.reason ] }
    end
  end

  test "with no card left to try, the lesson taught is still owed for" do
    with_payments do |fake|
      lose_hold(fake)
      sarah.payment_cards.active.each { _1.update!(status: "disabled") }
      answer(true)
      charges_at("2026-12-15 11:05")
      assert_equal [ "completed", "no_card" ], [ booked.reload.status, booked.unpaid_charge.reason ]
      assert_equal "there was no card to charge", booked.unpaid_charge.why
    end
  end

  test "a student who cancels late with no hold owes the lesson, recorded once" do
    with_payments do |fake|
      lose_hold(fake)
      travel_to(t("2026-12-14 16:00")) do
        Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", note: nil, now: Time.current).call
      end
      charges_at("2026-12-14 16:05")
      charges_at("2026-12-14 16:10")
      assert_equal [ "cancelled", 8000 ], [ booked.reload.status, booked.unpaid_charge.amount_cents ]
      assert_equal 1, Notification.where(kind: "lesson_unpaid", lesson: booked).count
    end
  end

  test "the third failed hold of a weekly lesson ends it when the coach calls it off" do
    series = recurring_series(:ravi_mondays)
    ravi = series.payer
    give_card(ravi)
    weeks = %w[2027-02-01 2027-02-08 2027-02-15].map do |date|
      create_confirmed(learner: :ravi_nair, starts_at: t("#{date} 19:00"), ends_at: t("#{date} 20:00"),
                       recurring_series: series, series_usual_starts_at: t("#{date} 19:00"))
    end
    weeks.first(2).each { Payments::HoldFailed.new(_1, now: t("2027-01-30 09:00")).call }
    @booked = weeks.last
    with_payments do |fake|
      holds_at("2027-02-13 09:00")
      drop_hold(fake, at: "2027-02-15 09:00")
      fake.decline_with = "issuer_declined"
      holds_at("2027-02-15 09:05")
      answer(false, at: "2027-02-15 10:00")
      assert_equal "cancelled", series.reload.status
    end
  end
end
