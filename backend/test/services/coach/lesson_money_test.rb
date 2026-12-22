require "test_helper"

class CoachLessonMoneyTest < ActiveSupport::TestCase
  def money(lesson) = Coach::LessonMoney.for(lesson)
  def line(lesson) = money(lesson)&.fetch(:line)

  test "a card-paid lesson shows the amount and what the coach receives after the fee" do
    assert_equal({ line: "You earn S$76.12", card_cents: 8000, coach_receives_cents: 7612 },
                 money(lessons(:marcus_today)))
  end

  test "the amounts follow the lesson's length" do
    marcus = lessons(:marcus_today)
    marcus.update!(ends_at: marcus.ends_at + 30.minutes)
    # S$120, less 3.4% (S$4.08) and S$1.
    assert_equal({ line: "You earn S$114.68", card_cents: 12_000, coach_receives_cents: 11_468 }, money(marcus))
  end

  test "a lesson credit covers in full has no line; one it covers in part names the card's part" do
    assert_nil money(lessons(:chloe_today))

    marcus = lessons(:marcus_today)
    marcus.update!(reserved_credit_minutes: 30)
    assert_equal "You earn S$37.56", line(marcus)
  end

  test "the card is named after whoever pays" do
    lessons(:chloe_today).update!(reserved_credit_minutes: 0)
    assert_equal "You earn S$76.12", line(lessons(:chloe_today))
  end

  test "a request waiting for the coach shows it; a lesson that is over or off does not" do
    assert_equal "You earn S$76.12", line(lessons(:james_wu_request))
    assert_nil money(lessons(:alex_sun)), "completed"
    assert_nil money(lessons(:james_wong_cancelled)), "cancelled"
  end

  test "a lesson that is over says what the student still owes, until it is paid or HiCoach pays the coach" do
    alex = lessons(:alex_sun)
    owed = UnpaidCharge.create!(lesson: alex, payer: alex.payer, amount_cents: 8000, reason: "issuer_declined")
    assert_equal({ line: "S$80 not paid yet", card_cents: 8000, coach_receives_cents: 7612 }, money(alex.reload))
    shown = Coach::LessonCard.for_list([ alex ], now: t("2026-12-12 08:45")).sole
    assert_equal "S$80 not paid yet", shown.dig(:money, :line)

    owed.update!(covered_at: Time.current, covered_by: users(:daniel))
    assert_nil money(alex.reload)
    owed.update!(covered_at: nil, covered_by: nil, paid_at: Time.current)
    assert_nil money(alex.reload)
  end

  test "it is on Home, Schedule and Requests, and not on the lesson's own screen" do
    travel_to(t("2026-12-12 08:45")) do
      daniel = coach_profiles(:daniel)
      home = Coach::HomeSummary.new(daniel, now: Time.current).call
      assert_equal "You earn S$76.12", home.dig(:today, :lessons).first.dig(:money, :line)

      details = Coach::LessonDetails.new(daniel, lessons(:marcus_today), now: Time.current).call
      assert_nil details.dig(:lesson, :money)
    end
  end
end
