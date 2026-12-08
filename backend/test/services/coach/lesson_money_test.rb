require "test_helper"

class CoachLessonMoneyTest < ActiveSupport::TestCase
  def money(lesson) = Coach::LessonMoney.for(lesson)
  def line(lesson) = money(lesson)&.fetch(:line)

  test "a card-paid lesson shows the amount and what the coach receives after the fee" do
    assert_equal({ line: "S$80 on Marcus's card · you receive S$76.28", card_cents: 8000, coach_receives_cents: 7628 },
                 money(lessons(:marcus_today)))
  end

  test "the amounts follow the lesson's length" do
    marcus = lessons(:marcus_today)
    marcus.update!(ends_at: marcus.ends_at + 30.minutes)
    # S$120, less 3.4% (S$4.08) and S$1.
    assert_equal({ line: "S$120 on Marcus's card · you receive S$114.92", card_cents: 12_000, coach_receives_cents: 11_492 }, money(marcus))
  end

  test "a lesson credit covers in full has no line; one it covers in part names the card's part" do
    assert_nil money(lessons(:chloe_today))

    marcus = lessons(:marcus_today)
    marcus.update!(reserved_credit_minutes: 30)
    assert_equal "S$40 on Marcus's card · you receive S$37.64", line(marcus)
  end

  test "the card is named after whoever pays" do
    lessons(:chloe_today).update!(reserved_credit_minutes: 0)
    assert_equal "S$80 on Lisa's card · you receive S$76.28", line(lessons(:chloe_today))
  end

  test "a request waiting for the coach shows it; a lesson that is over or off does not" do
    assert_equal "S$80 on James's card · you receive S$76.28", line(lessons(:james_wu_request))
    assert_nil money(lessons(:alex_sun)), "completed"
    assert_nil money(lessons(:james_wong_cancelled)), "cancelled"
  end

  test "it is on Home, Schedule and Requests, and not on the lesson's own screen" do
    travel_to(t("2026-12-12 08:45")) do
      daniel = coach_profiles(:daniel)
      home = Coach::HomeSummary.new(daniel, now: Time.current).call
      assert_equal "S$80 on Marcus's card · you receive S$76.28", home.dig(:today, :lessons).first.dig(:money, :line)

      details = Coach::LessonDetails.new(daniel, lessons(:marcus_today), now: Time.current).call
      assert_nil details.dig(:lesson, :money)
    end
  end
end
