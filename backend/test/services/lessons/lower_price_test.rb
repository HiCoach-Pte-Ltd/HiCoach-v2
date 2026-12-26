require "test_helper"

# The coach lowers the price of one booked lesson (M169): Sarah Koh's own lesson with Daniel at S$80, Tue 15 Dec
# 10:00 to 11:00, becomes S$60.
class LessonsLowerPriceTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def ended = t("2026-12-15 11:02")
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  def lesson(minutes: 60, **attributes)
    @lesson ||= create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 10:00") + minutes.minutes, **attributes)
  end

  def edit(at: now, **params) = Lessons::EditDetails.new(daniel, lesson, ActionController::Parameters.new(params), now: at).call
  def lower(cents, at: now) = edit(hourly_rate_cents: cents, at: at)
  def form(at: now) = Coach::LessonDetails.new(daniel, lesson.reload, now: at).call.dig(:edit, :price)
  def refused(code) = assert_equal(code, assert_raises(Requests::Refused) { yield }.code)
  def notices = Notification.where(kind: "lesson_price_lowered", lesson: lesson)
  def hold = Payments::PlaceHold.new(lesson, now: now).call
  def charge = Payments::Charge.new(lesson.reload, now: ended).call
  def earned = CoachEarning.where(lesson: lesson).pluck(:amount_cents)

  test "S$80 is held, the price goes down to S$60, and S$60 is taken: the coach gets S$56.84" do
    give_card(sarah)
    with_payments do |fake|
      held = hold
      lower(6000)
      # A larger hold stays: nothing new is asked of the card.
      travel_to(now) { CardHoldsJob.perform_now }
      assert_equal [ [ held.id, "held", 8000 ] ], lesson.card_payments.pluck(:id, :status, :amount_cents)
      charge
      assert_equal [ [ held.intent_id, 6000 ] ], fake.captured
    end
    # S$60 less 3.6% (S$2.16) and S$1.
    assert_equal [ 5684 ], earned
  end

  test "lowered before the hold, S$60 is held; a late cancellation costs S$60" do
    give_card(sarah)
    lower(6000)
    with_payments do |fake|
      assert_equal 6000, hold.amount_cents
      Lessons::CancelByStudent.new(sarah, lesson.reload, scope: "this_lesson", now: t("2026-12-15 08:00")).call
      charge
      assert_equal [ 6000 ], fake.captured.map(&:last)
    end
    assert_equal [ 5684 ], earned
  end

  test "a payment that waits for her bank is asked for again at the lower price" do
    give_card(sarah)
    with_payments do |fake|
      fake.needs_action = true
      assert_equal "needs_action", hold.status
      lower(6000)
      assert_equal 6000, Payments::Approval.new(lesson.reload, sarah, now: now).amount_cents
    end
  end

  test "an hour and a half at S$60 an hour is S$90, and credit pays for the same time as before" do
    lesson(minutes: 90, reserved_credit_minutes: 60)
    assert_equal 4000, Lessons::Payment.new(lesson.reload, now: now).card_cents
    lower(6000)
    assert_equal [ 9000, 60 ], [ lesson.reload.price_cents, lesson.reserved_credit_minutes ]
    assert_equal 3000, Lessons::Payment.new(lesson, now: now).card_cents
    assert_match "from S$120 to S$90. S$30 is charged to your card", notices.sole.body
  end

  test "she is told once, with the old price, the new one and what her card pays" do
    lower(6000)
    lower(6000)
    notice = notices.sole
    assert_equal sarah, notice.user
    assert_equal [ "Lesson on Tue 15 Dec costs less",
                   "Daniel lowered the price of your lesson on Tue 15 Dec, 10:00 am from S$80 to S$60. S$60 is charged to your card when it ends." ],
                 [ notice.title, notice.body ]
  end

  test "only lower, and never under the lowest price" do
    lowest = CoachSport.rate_range.min
    [ 8001, lowest - 1, 0, -100, "6000", nil, 60.5 ].each { |cents| refused("price_lower") { lower(cents) } }
    assert_equal [ 8000, 0 ], [ lesson.reload.rate_cents, notices.count ]
    lower(lowest)
    assert_equal lowest, lesson.reload.rate_cents
    assert_nil form
  end

  test "a refused price saves nothing else that was sent with it" do
    refused("price_lower") { edit(title: "Serves", hourly_rate_cents: 9000) }
    assert_nil lesson.reload.title
  end

  test "the coach's screen has the price while it can be lowered" do
    assert_equal({ hourly_rate_cents: 8000,
                   hint: "For this lesson only. You can lower it, to #{Copy.money(CoachSport.rate_range.min)} or more. Sarah is told and pays the new price." }, form)
    assert_nil form(at: t("2026-12-15 10:00"))
    refused("price_fixed") { lower(6000, at: t("2026-12-15 10:00")) }
  end

  test "not with a promo code, credit that pays all of it, the old app's money, or money taken early" do
    closed = -> do
      assert_nil form
      refused("price_fixed") { lower(6000) }
    end
    lesson.update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50))
    closed.call
    lesson.update!(promo_code: nil, reserved_credit_minutes: 60)
    closed.call
    # The card pays only the distance charge, so a lower price would change nothing for Sarah.
    lesson.update!(surcharge_cents: 3000)
    closed.call
    lesson.update!(surcharge_cents: 0, reserved_credit_minutes: 0, paid_in_old_app: true)
    closed.call
    lesson.update!(paid_in_old_app: false)
    card = give_card(sarah)
    CardPayment.create!(lesson: lesson, payer: sarah, payment_card: card, amount_cents: 8000, charged_cents: 8000, status: "held", intent_id: "int_early",
                        held_at: now, taken_early_at: now)
    closed.call
    CardPayment.delete_all
    assert form
    assert_equal 0, notices.count
  end

  test "one week of a weekly lesson: the other weeks keep their price, and a rise for the weekly lesson leaves it alone" do
    @lesson = lessons(:chloe_dec_19)
    @lesson.update!(reserved_credit_minutes: 0)
    series = @lesson.recurring_series
    others = series.lessons.where(status: "confirmed").where.not(id: @lesson.id).pluck(:id, :rate_cents)
    refused("invalid_scope") { edit(scope: "all_later", hourly_rate_cents: 6000) }
    lower(6000)
    assert_equal others, series.lessons.where(status: "confirmed").where.not(id: @lesson.id).pluck(:id, :rate_cents)

    Prices::SeriesRates.plan_rise(series, 9000, now, nil)
    assert_equal 6000, @lesson.reload.rate_cents
    assert_equal [ 9000 ], series.lessons.where(status: "confirmed", starts_at: now..).where.not(id: @lesson.id).distinct.pluck(:rate_cents)
    Prices::SeriesRates.undo_rise(series.reload)
    Prices::SeriesRates.drop(series, 7000, now)
    assert_equal 6000, @lesson.reload.rate_cents
  end

  # A weekly S$80 lesson, S$90 from 27 Dec, and the week of 2 Jan lowered from S$90 to S$85.
  def week_lowered_below_a_planned_rise
    series = lessons(:chloe_dec_19).recurring_series
    change_rate(9000, starts_on: "2026-12-27")
    @lesson = series.lessons.where(status: "confirmed").where("starts_at > ?", t("2026-12-27 00:00")).order(:starts_at).first
    @lesson.update!(reserved_credit_minutes: 0)
    @lesson.dup.update!(starts_at: @lesson.starts_at + 1.week, ends_at: @lesson.ends_at + 1.week, series_usual_starts_at: @lesson.series_usual_starts_at + 1.week)
    assert_equal 9000, @lesson.rate_cents
    lower(8500)
    series
  end

  def change_rate(cents, **more)
    tennis = CoachSport.find_or_create_by!(coach_profile: daniel, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = ActionController::Parameters.new(hourly_rate_cents: cents, applies_to: "all_series", **more)
    Prices::Change.new(daniel, tennis.id, params, now: now).call
  end

  test "a week lowered below a planned rise costs no more than the others once the rise is off" do
    series = week_lowered_below_a_planned_rise
    Prices::Planned.new(daniel, now: now).cancel!(series.reload.price_change_id)
    assert_equal [ 8000 ], series.lessons.where(status: "confirmed", starts_at: now..).distinct.pluck(:rate_cents)
  end

  test "a week lowered below a planned rise keeps its price when the rise becomes a bigger one" do
    series = week_lowered_below_a_planned_rise
    change_rate(10_000, starts_on: "2026-12-27")
    assert_equal 8500, @lesson.reload.rate_cents
    assert_equal [ 10_000 ], series.lessons.where(status: "confirmed", starts_at: t("2026-12-27 00:00")..).where.not(id: @lesson.id).distinct.pluck(:rate_cents)
  end

  test "a week lowered below a planned rise costs what the others do when the rise becomes a smaller or a later one" do
    week_lowered_below_a_planned_rise
    change_rate(8300, starts_on: "2026-12-27")
    assert_equal 8300, @lesson.reload.rate_cents
    change_rate(9500, starts_on: (@lesson.starts_at.to_date + 1).iso8601)
    assert_equal 8000, @lesson.reload.rate_cents
  end

  test "the notice names the distance charge that is paid beside the price" do
    lesson.update!(surcharge_cents: 1000)
    lower(6000)
    assert_includes notices.sole.body, "from S$80 to S$60. With the S$10 distance charge, S$70 is charged to your card when it ends."
  end
end
