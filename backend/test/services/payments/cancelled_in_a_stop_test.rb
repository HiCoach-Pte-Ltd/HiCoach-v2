require "test_helper"

# A student with no card cancels late while staff have stopped the cards (Payments::WithoutCard.cancelled_late). The stop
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

  test "one cancelled in time or by the coach owes nothing, and one called off for weather is staff's to decide" do
    in_time, by_coach, rained = lesson("2026-12-18 10:00"), lesson, lesson("2026-12-15 13:00")
    reports = capture_error_reports(MoneyWatchJob::LessonNotPaidFor) do
      in_a_stop do
        cancel(in_time)
        { by_coach => "coach", rained => "weather" }.each do |one, reason|
          Cancellation.create!(lesson: one, reason: reason, inside_window: true, cancelled_at: Time.current)
          one.update!(status: "cancelled")
        end
      end
      2.times { run_jobs }
    end
    assert_empty owed
    assert_equal [ rained.id ], reports.map { _1.error.message[/\h{8}-\S+/] }
  end

  test "not one whose payer never paid by card, that the old app had over already, or that its payer was never asked to accept" do
    never_asked, old, not_set_up = lesson, lesson("2026-12-15 22:00"), lesson("2026-12-15 14:00", payer: users(:marcus))
    series = RecurringSeries.create!(coach_profile: never_asked.coach_profile, sport: never_asked.sport, learner: never_asked.learner, payer: sarah, status: "active",
                                     weekday: 2, start_minute: 1200, duration_minutes: 60, starts_on: Date.new(2026, 12, 15), rate_cents: 8000, coach_confirmed_at: t("2026-12-11 09:00"))
    never_asked.update!(recurring_series: series, series_usual_starts_at: never_asked.starts_at)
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
