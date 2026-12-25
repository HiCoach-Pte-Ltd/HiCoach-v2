require "test_helper"

# A student with no card cancels late, or the coach calls a lesson off for weather, while staff have stopped the cards (Payments::WithoutCard.cancelled). The stop
# is from Mon 14 Dec 2026, 9:00 am, to Tue 15 Dec, 4:00 pm.
class Payments::CancelledInAStopTest < ActiveSupport::TestCase
  include ActiveSupport::Testing::ErrorReporterAssertions

  def sarah = users(:sarah_koh)

  setup do
    sarah.update!(airwallex_customer_id: "cus_1")
    Payments.gateway = Payments::Fake.new
  end

  teardown { Payments.gateway = nil }

  def lesson(at = "2026-12-15 20:00", **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 1.hour, **attributes)
  end

  def cancel(lesson) = Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call

  # A week of a weekly lesson the coach booked as confirmed: its payer was never asked to accept it.
  def weekly(lesson)
    series = RecurringSeries.create!(coach_profile: lesson.coach_profile, sport: lesson.sport, learner: lesson.learner, payer: sarah, status: "active",
                                     weekday: 2, start_minute: 1200, duration_minutes: 60, starts_on: Date.new(2026, 12, 15), rate_cents: 8000, coach_confirmed_at: t("2026-12-11 09:00"))
    lesson.tap { _1.update!(recurring_series: series, series_usual_starts_at: _1.starts_at) }
  end

  def end_card(status) = sarah.payment_cards.active.sole.update!(status: status, replaced_at: Time.current)
  def charged = CardPayment.where(status: "charged").pluck(:lesson_id, :charged_cents)

  # The block is run on Tue 15 Dec, noon, with the cards stopped.
  def in_a_stop
    travel_to t("2026-12-14 09:00")
    pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
    travel_to t("2026-12-15 12:00")
    yield
    run_jobs
    assert_empty UnpaidCharge.all, "nothing is owed while the cards are stopped"
    assert_empty CardPayment.all
    travel_to t("2026-12-15 16:00")
    pause.update!(ended_at: Time.current)
  end

  def run_jobs = [ CardHoldsJob, CardChargesJob, MoneyWatchJob ].each(&:perform_now)
  def owed = UnpaidCharge.pluck(:lesson_id, :payer_id, :amount_cents, :reason)
  def told = Notification.where(user: sarah, kind: "lesson_unpaid").pluck(:lesson_id)

  test "it is owed once the cards are on again, once, and staff aren't told that nothing is" do
    booked = lesson
    assert_no_error_reported do
      in_a_stop do
        cancel(booked)
        money = Coach::LessonCardMoney.new(booked.reload, Lessons::Payment.new(booked, now: Time.current), now: Time.current).call
        assert_equal [ :open, nil ], [ money.state, money.note ]
      end
      3.times { run_jobs }
      assert_equal [ [ booked.id, sarah.id, 8000, UnpaidCharge::NO_CARD ] ], owed
      assert_equal [ booked.id ], told
      assert_empty CoachEarning.where(lesson: booked)

      give_card(sarah)
      2.times { Payments::Unpaid.pay(sarah, now: Time.current) }
      3.times { run_jobs }
      assert_equal [ 8000 ], CardPayment.where(lesson: booked, status: "charged").pluck(:charged_cents)
      assert_equal 1, CoachEarning.where(lesson: booked, source: "cancellation_charge").count
      assert booked.reload.unpaid_charge.paid?
    end
  end

  test "credit pays first: only the rest is owed, and nothing when it pays for all" do
    half, whole = lesson(reserved_credit_minutes: 30), lesson("2026-12-15 22:00", reserved_credit_minutes: 60)
    in_a_stop { [ half, whole ].each { cancel(_1) } }
    assert_no_error_reported { run_jobs }
    assert_equal [ [ half.id, sarah.id, 4000, UnpaidCharge::NO_CARD ] ], owed
  end

  test "a card saved before the first run after the stop pays for it, once" do
    booked = lesson
    in_a_stop { cancel(booked) }
    give_card(sarah)
    3.times { run_jobs }
    assert_equal [ 8000 ], CardPayment.where(lesson: booked, status: "charged").pluck(:charged_cents)
    assert_empty owed
  end

  test "one cancelled in time or by the coach owes nothing" do
    in_time, by_coach = lesson("2026-12-18 10:00"), lesson
    assert_no_error_reported do
      in_a_stop do
        cancel(in_time)
        call_off(by_coach, "other")
      end
      2.times { run_jobs }
    end
    assert_empty owed
  end

  # --- Called off for weather (M251) ----------------------------------------------------------------

  def call_off(lesson, reason = "weather")
    Lessons::CancelByCoach.new(coach_profiles(:daniel), lesson, reason: reason, scope: "this_lesson", now: Time.current).call
  end

  def credit = Credits.balance(payer_id: sarah.id, coach_profile_id: coach_profiles(:daniel).id, sport_id: sports(:tennis).id, now: Time.current).minutes
  def line(lesson) = Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: Time.current).intro

  test "called off for weather: she owes it once the cards are on again, and the hour of credit comes when it is paid, once" do
    rained = lesson("2026-12-15 13:00")
    assert_no_error_reported do
      in_a_stop do
        call_off(rained)
        money = Coach::LessonCardMoney.new(rained.reload, Lessons::Payment.new(rained, now: Time.current), now: Time.current).call
        assert_equal [ :open, nil ], [ money.state, money.note ]
        assert_equal 0, credit
        assert_match(/S\$80 isn't paid yet\. Once it is, you get 1 credit for booked or new lessons with Daniel\./, line(rained))
      end
      3.times { run_jobs }
      assert_equal [ [ rained.id, sarah.id, 8000, UnpaidCharge::NO_CARD ] ], owed
      assert_equal [ 0, [ rained.id ] ], [ credit, told ]
      assert_empty CoachEarning.where(lesson: rained)

      give_card(sarah)
      2.times { Payments::Unpaid.pay(sarah, now: Time.current) }
      3.times { run_jobs }
      assert_equal [ [ rained.id, 8000 ] ], charged
      assert_equal 7612, CoachEarning.where(lesson: rained).sole.amount_cents
      assert_equal [ 60, 1 ], [ credit, CreditBatch.where(lesson_id: rained.id).count ]
    end
  end

  test "called off for weather, and a card saved before the first run after the stop: it is charged, and then the hour comes" do
    rained = lesson("2026-12-15 13:00")
    in_a_stop { call_off(rained) }
    give_card(sarah)
    assert_equal 0, credit
    3.times { run_jobs }
    assert_equal [ [ [ rained.id, 8000 ] ], [], 60 ], [ charged, owed, credit ]
  end

  test "called off for weather with credit: what the card still owes keeps the hour back, and credit for all of it doesn't" do
    half, whole = lesson("2026-12-15 13:00", reserved_credit_minutes: 30), lesson("2026-12-15 12:00", reserved_credit_minutes: 60)
    in_a_stop do
      call_off(half)
      assert_equal 0, credit
      travel_to t("2026-12-15 11:30")
      call_off(whole)
      assert_equal 60, credit
    end
    run_jobs
    assert_equal [ [ [ half.id, sarah.id, 4000, UnpaidCharge::NO_CARD ] ], 60 ], [ owed, credit ]
  end

  test "called off for weather with a card there all along: charged once the cards are on again, and the hour comes then" do
    rained = lesson("2026-12-15 13:00")
    in_a_stop do
      give_card(sarah)
      travel 1.minute
      call_off(rained)
      assert_equal 0, credit
    end
    3.times { run_jobs }
    assert_equal [ [ [ rained.id, 8000 ] ], [], 60 ], [ charged, owed, credit ]
  end

  test "Daniel agrees to her report of rain before the lesson: the same" do
    rained = lesson("2026-12-15 13:00")
    in_a_stop do
      Weather::StudentReport.new(sarah, rained, stopped_at: nil, now: Time.current).call
      Weather::AnswerStudentReport.new(rained, agree: true, by: users(:daniel), now: Time.current).call
      assert_equal 0, credit
    end
    run_jobs
    assert_equal [ [ [ rained.id, sarah.id, 8000, UnpaidCharge::NO_CARD ] ], 0 ], [ owed, credit ]
  end

  test "a week its payer was never asked to accept, called off for weather, stays staff's to decide" do
    week = weekly(lesson("2026-12-15 13:00"))
    reports = capture_error_reports(MoneyWatchJob::LessonNotPaidFor) do
      in_a_stop { call_off(week) }
      2.times { run_jobs }
    end
    assert_equal [ [], [], [ week.id ] ], [ charged, owed, reports.map { _1.error.message[/\h{8}-\S+/] } ]
  end

  test "called off for weather and never paid: a year on it is still owed, and there is still no hour" do
    rained = lesson("2026-12-15 13:00")
    in_a_stop { call_off(rained) }
    run_jobs
    travel_to t("2027-12-01 10:00")
    assert_no_error_reported { 2.times { run_jobs } }
    Credits::AfterPayment.settle(rained.id)
    assert_equal [ [ [ rained.id, sarah.id, 8000, UnpaidCharge::NO_CARD ] ], 0 ], [ owed, credit ]
    assert_match(/S\$80 isn't paid yet\. Once it is, you get 1 credit/, line(rained))
  end

  test "called off for weather, and nothing could record it for 30 days: staff are told once, no hour comes, and the pages say so" do
    rained = lesson("2026-12-15 13:00")
    in_a_stop { call_off(rained) }
    travel_to t("2027-01-14 12:30")
    said = "Daniel cancelled this lesson for the weather on Tue 15 Dec. Nothing was charged to your card, and no credit came back."
    assert_equal said, line(rained)
    reports = capture_error_reports(MoneyWatchJob::LessonNotPaidFor) { 3.times { run_jobs } }
    assert_equal [ rained.id ], reports.map { _1.error.message[/\h{8}-\S+/] }
    give_card(sarah)
    run_jobs
    assert_equal [ [], [], 0 ], [ charged, owed, credit ]
    assert_equal "#{said} HiCoach has been asked to look at it.", line(rained)
    assert_equal [ "Not charged through HiCoach", "Cancelled" ], Student::PaymentLine.new(Lesson.find(rained.id), sarah).then { [ _1.call, _1.short ] }
    assert_equal "Nothing charged to Sarah's card", Coach::LessonDetails.new(coach_profiles(:daniel), Lesson.find(rained.id), now: Time.current).call[:payment][:line]
  end

  test "called off for weather before the cards were stopped: as always, the hour comes at once" do
    give_card(sarah)
    rained = lesson("2026-12-14 09:30")
    travel_to t("2026-12-14 08:50")
    CardHoldsJob.perform_now
    call_off(rained)
    assert_equal 60, credit
  end

  test "not one whose payer never paid by card, that the old app had over already, or that its payer was never asked to accept" do
    never_asked, old, not_set_up = lesson, lesson("2026-12-15 22:00"), lesson("2026-12-15 14:00", payer: users(:marcus))
    weekly(never_asked)
    in_a_stop do
      [ never_asked, old, not_set_up ].each do |one|
        Cancellation.create!(lesson: one, reason: "student", inside_window: true, cancelled_at: Time.current)
        one.update!(status: "cancelled")
      end
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: old.id, created_at: 1.hour.from_now)
    end
    run_jobs
    assert_empty owed
  end

  { "none before" => false, "one that had ended before" => true }.each do |cards, had_one|
    test "a week its payer was never asked to accept isn't charged to a card saved only after they cancelled it, and staff are told: #{cards}" do
      week = weekly(lesson)
      reports = capture_error_reports(MoneyWatchJob::LessonNotPaidFor) do
        in_a_stop do
          if had_one
            give_card(sarah)
            end_card("disabled")
            travel 1.minute
          end
          cancel(week)
          travel 1.minute
          give_card(sarah)
        end
        3.times { run_jobs }
      end
      assert_equal [ [], [], [ week.id ] ], [ charged, owed, reports.map { _1.error.message[/\h{8}-\S+/] } ]
    end
  end

  { "that card" => false, "the one that took its place" => true }.each do |card, replaced|
    test "a week cancelled late with a card is charged to #{card}" do
      week = weekly(lesson)
      assert_no_error_reported do
        in_a_stop do
          give_card(sarah)
          travel 1.minute
          cancel(week)
          travel 1.minute
          if replaced
            end_card("replaced")
            give_card(sarah)
          end
        end
        3.times { run_jobs }
      end
      assert_equal [ [ [ week.id, 8000 ] ], [] ], [ charged, owed ]
    end
  end

  test "a week cancelled late with a card that has ended since, with none in its place, is staff's to decide" do
    week = weekly(lesson)
    reports = capture_error_reports(MoneyWatchJob::LessonNotPaidFor) do
      in_a_stop do
        give_card(sarah)
        travel 1.minute
        cancel(week)
        travel 1.minute
        end_card("disabled")
      end
      3.times { run_jobs }
    end
    assert_equal [ [], [], [ week.id ] ], [ charged, owed, reports.map { _1.error.message[/\h{8}-\S+/] } ]
  end

  test "Your card doesn't say that nothing is taken while a lesson cancelled in the stop is still to be charged" do
    line = -> { Student::CardPage.new(sarah, now: Time.current).facts_line }
    assert_match(/\ANothing is taken when you add a card\. /, line.call)
    booked = lesson
    in_a_stop { cancel(booked) }
    assert_match(/\AS\$80 for a cancelled lesson is still to be taken from your card\. /, line.call)
    give_card(sarah)
    run_jobs
    assert_match(/\ANothing is taken when you add a card\. /, line.call)
  end

  test "one staff were told nothing is owed for stays theirs" do
    booked = lesson
    in_a_stop do
      cancel(booked)
      JobRun.told!(Payments::WithoutCard::TOLD, [ booked ])
    end
    run_jobs
    assert_empty owed
  end

  test "somebody moved from the old app owes it too, and a stop that left the cards on changes nothing" do
    sarah.update!(airwallex_customer_id: nil)
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id)
    booked = lesson
    in_a_stop { cancel(booked) }
    Pause.update_all(cards_stopped: false)
    assert_empty Payments::Charge.cancellations_owed
    Pause.update_all(cards_stopped: true)
    run_jobs
    assert_equal [ [ booked.id, sarah.id, 8000, UnpaidCharge::NO_CARD ] ], owed
  end
end
