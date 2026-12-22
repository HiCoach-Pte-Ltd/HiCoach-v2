require "test_helper"

# What the card really pays for a lesson with a distance charge (spec, "Distance surcharges"): always by card,
# whatever credit covers; and only for a trip that happened, unless the coach chose at booking to charge it all
# the same. Sarah Koh's S$80 lessons with Daniel, S$30 for the distance.
class SurchargesChargedTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  # Tue 15 Dec 10:00, its hold placed on Sat 12 Dec.
  def held(**attributes)
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"),
                              surcharge_cents: 3000, surcharge_km: 5, **attributes)
    CardHoldsJob.perform_now
    lesson
  end

  def at(time, *jobs)
    travel_to t(time)
    yield if block_given?
    jobs.each(&:perform_now)
  end

  def cancel_late(lesson) = Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
  def amounts(lesson) = lesson.card_payments.map { [ _1.amount_cents, _1.charged_cents ] }
  def earned(lesson) = daniel.coach_earnings.where(lesson: lesson).sum(:amount_cents)

  test "credit for the whole lesson leaves the distance charge on the card, charged at the lesson's end" do
    with_payments do
      give_credit(sarah, 60)
      lesson = held
      assert_equal [ [ 3000, nil ] ], amounts(lesson)
      at("2026-12-15 11:00", CardChargesJob)
      assert_equal [ [ 3000, 3000 ] ], amounts(lesson.reload)
      assert_equal lesson.fee.coach_receives_cents(3000), earned(lesson)
    end
  end

  test "a late cancellation of a lesson half on credit pays the card's half, without the trip that didn't happen" do
    with_payments do
      credit = give_credit(sarah, 30)
      lesson = held
      at("2026-12-14 18:00", CardChargesJob) { cancel_late(lesson) }
      assert_equal [ [ 7000, 4000 ] ], amounts(lesson.reload)
      assert_equal lesson.fee.coach_receives_cents(4000), earned(lesson)
      assert_equal [ "used" ], credit.credit_uses.pluck(:status)
    end
  end

  test "with the trip charged all the same, it pays both" do
    with_payments do
      give_credit(sarah, 30)
      lesson = held(surcharge_when_no_trip: true)
      at("2026-12-14 18:00", CardChargesJob) { cancel_late(lesson) }
      assert_equal [ [ 7000, 7000 ] ], amounts(lesson.reload)
    end
  end

  test "the coach cancelling for a reason of their own charges nothing, the trip neither, and lets the hold go" do
    with_payments do |fake|
      lesson = held(surcharge_when_no_trip: true)
      at("2026-12-14 18:00", CardChargesJob, CardHoldsJob) do
        Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: Time.current).call
      end
      assert_empty fake.captured
      assert_equal [ "released" ], lesson.card_payments.reload.map(&:status)
      assert_equal [ 0, "cancelled_within_24_hours" ], [ earned(lesson), PenaltyPoint.find_by!(lesson: lesson).reason ]
    end
  end
end
