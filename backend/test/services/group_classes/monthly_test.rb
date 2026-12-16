require "test_helper"

# Monthly subscriptions to a weekly class (spec, "Monthly subscriptions", Joshua, 11 Dec 2026), at his
# price of S$180 a month. Nobody can start paying monthly any more (spec, Group classes, "Paying"), so
# these are students who paid monthly before that (pay_monthly_as_before), and what still runs for them. The class is 1 hour every Wednesday at 8:00 am from 16 Dec 2026: December has
# 5 Wednesdays, 3 of them left, and January has 4.
class GroupClasses::MonthlyTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def marcus = learners(:marcus)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @class = make_weekly
    @series = @class.group_class_series
    give_card(users(:marcus))
  end

  def make_weekly(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 1, title: "Beginners' clinic",
               rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  # Pays for each class.
  def join(user = :marcus, at: now, **who)
    who = { myself: true } if who.empty?
    travel_to(at) { GroupClasses::Join.new(@class, users(user), now: at, **who).call }
  end

  # Paid monthly before monthly payments were taken out: the ClassMonth.
  def subscribe(user = :marcus, at: now) = travel_to(at) { pay_monthly_as_before(@class, users(user), now: at) }

  def week(date) = @series.group_classes.find_by!(starts_at: t("#{date} 08:00"))
  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }

  # January's classes are made before the 1st, then its payments are taken.
  def start_january
    travel_to(t("2026-12-31 03:23")) { GroupClasses::ExtendWeekly.new(@series, now: Time.current).call }
    run_job(t("2027-01-01 00:05"))
  end

  def cancel(group_class, reason: "other", at: t("2026-12-17 10:00"))
    travel_to(at) do
      GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: reason, detail: nil, note: nil, now: at).call
    end
  end

  def stop(at: t("2026-12-17 10:00"))
    travel_to(at) do
      GroupClasses::Leave.new(@series.class_to_show(at), users(:marcus), learner_id: marcus.id, scope: "every_week", now: at).call
    end
  end

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  def told(user, kind) = Notification.where(user: users(user), kind: kind)
  def month(date) = ClassMonth.where(learner: marcus, month: Date.parse(date)).order(:created_at).last
  def member = @series.members.find_by!(learner: marcus)
  def earned = CoachEarning.where(source: "class_month").order(:created_at).pluck(:amount_cents)

  test "joining partway pays for the classes left, and the coach gets each class's part once it is over" do
    with_payments do |fake|
      assert_equal "paid", subscribe.status
      assert_equal [ 10_800 ], fake.captured.map(&:last), "3 of 5 of S$180"
      assert_equal [ true ], @series.group_classes.flat_map { _1.places.pluck(:monthly) }.uniq
      assert_equal true, told(:daniel, "class_joined").sole.data["pays_monthly"]

      run_job(t("2026-12-14 08:00"))
      assert_empty fake.held, "no class is held for"
      run_job(t("2026-12-16 08:55"))
      assert_empty earned
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 3403 ], earned
      run_job(t("2026-12-30 09:05"))
      # S$108 less 3.6% (S$3.89), S$0.50 and S$1.50 for 3 hours is S$102.11.
      assert_equal [ 3403, 3403, 3405 ], earned.sort
      assert_equal 1, fake.captured.size
    end
  end

  test "on the 1st the whole month is paid, the same with four classes, and only once" do
    with_payments do |fake|
      subscribe
      start_january
      run_job(t("2027-01-01 00:10"))
      assert_equal [ 10_800, 18_000 ], fake.captured.map(&:last)
      assert_equal [ [ 4500 ] * 4, 17_102 ], [ month("2027-01-01").shares.pluck(:cents), month("2027-01-01").shares.sum(:coach_cents) ]
    end
  end

  test "a week given up isn't refunded and costs nothing more, and the coach still gets its part" do
    with_payments do |fake|
      subscribe
      at = t("2026-12-16 07:00")
      travel_to(at) { GroupClasses::Leave.new(@class, users(:marcus), learner_id: marcus.id, scope: "this_class", now: at).call }
      assert_nil @class.places.sole.late_charge_cents
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 3403 ], earned
      assert_equal 1, fake.captured.size
    end
  end

  test "a class the coach cancels comes off the next month" do
    with_payments do |fake|
      subscribe
      cancel(week("2026-12-23"))
      assert_equal 3600, told(:marcus, "class_cancelled").sole.data["month_back_cents"]
      start_january
      assert_equal [ 10_800, 14_400 ], fake.captured.map(&:last)
      assert_equal 17_102, month("2027-01-01").shares.sum(:coach_cents), "January is worth the same to the coach"
      assert_equal 2, earned.size, "nothing for the cancelled class"
      assert_empty CardRefund.all
    end
  end

  test "with no next month it goes back to the card" do
    with_payments do |fake|
      subscribe
      stop
      cancel(week("2026-12-23"), at: t("2026-12-18 10:00"))
      run_job(t("2026-12-18 10:05"))
      refund = CardRefund.sole
      assert_equal [ 3600, month("2026-12-01") ], [ refund.amount_cents, refund.class_month ]
      CardRefundsJob.perform_now
      assert_equal [ 3600 ], fake.refunds.values.map { _1[:amount_cents] }
      run_job(t("2026-12-18 10:10"))
      assert_equal 1, CardRefund.count
    end
  end

  test "weather gives nothing back, before the class or during it" do
    with_payments do
      subscribe
      cancel(@class, reason: "weather", at: t("2026-12-16 07:00"))
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 3403 ], earned
      assert_nil told(:marcus, "class_cancelled").sole.data["month_back_cents"]
    end
  end

  test "stopping keeps the place to the end of the month paid for, and nothing more is charged" do
    with_payments do |fake|
      subscribe
      stop
      assert_equal Date.new(2026, 12, 31), member.leaves_on
      assert_equal "2026-12-31", told(:daniel, "class_left").sole.data["last_day"]
      assert_equal %w[confirmed confirmed confirmed cancelled],
                   @series.group_classes.order(:starts_at).map { |c| c.places.find_by!(learner: marcus).status }
      assert_equal "class_no_place", refusal { stop(at: t("2026-12-17 11:00")) }

      start_january
      assert_equal [ "cancelled", 1 ], [ member.status, fake.captured.size ]
      assert_not week("2027-01-13").places.confirmed.exists?(learner: marcus)
    end
  end

  test "a payment declined on the 1st is told at once, and the place goes 24 hours before the first class" do
    with_payments do |fake|
      subscribe
      fake.decline_with = "issuer_declined"
      start_january
      note = told(:marcus, "class_month_unpaid").sole
      assert_equal [ 18_000, "2027-01-05T08:00:00+08:00" ], note.data.values_at("amount_cents", "pay_by")
      assert_equal [ "unpaid", "confirmed" ], [ month("2027-01-01").status, member.status ]

      run_job(t("2027-01-05 07:55"))
      assert_equal "confirmed", member.status
      run_job(t("2027-01-05 08:00"))
      assert_equal [ "failed", "cancelled" ], [ month("2027-01-01").status, member.status ]
      assert_not week("2027-01-06").places.confirmed.exists?(learner: marcus)
      assert_equal [ 1, 1 ], [ told(:marcus, "class_month_lost").count, told(:daniel, "class_month_lost").count ]
      run_job(t("2027-01-05 08:05"))
      assert_equal [ 1, 1 ], [ told(:marcus, "class_month_unpaid").count, fake.captured.size ]
    end
  end

  test "an unpaid month can be paid on its page" do
    with_payments do |fake|
      subscribe
      fake.decline_with = "issuer_declined"
      start_january
      fake.decline_with = nil
      travel_to(t("2027-01-02 10:00")) do
        page = Payments::MonthApproval.new(month("2027-01-01"), users(:marcus), now: Time.current)
        assert_equal [ :month, t("2027-01-05 08:00") ], [ page.reason, page.approve_by ]
        intent = page.start.fetch(:intent_id)
        fake.approve(intent)
        assert_predicate page.finish(intent), :paid?
      end
      run_job(t("2027-01-05 08:00"))
      assert_equal [ "confirmed", [ 10_800, 18_000 ] ], [ member.status, fake.captured.map(&:last) ]
    end
  end

  test "the bank's approval comes before the place, and one nobody finishes is dropped" do
    with_payments do |fake|
      fake.needs_action = true
      month = subscribe
      assert_equal [ "starting", 0 ], [ month.status, @class.joined ]
      intent = travel_to(now + 1.minute) { Payments::MonthApproval.new(month, users(:marcus), now: Time.current).start.fetch(:intent_id) }
      # They approved it and closed the page: the job finishes it.
      fake.approve(intent)
      run_job(now + 5.minutes)
      assert_equal [ 1, [ 10_800 ] ], [ @class.joined, fake.captured.map(&:last) ]

      give_card(users(:priya))
      left = subscribe(:priya)
      run_job(now + 30.minutes)
      assert_equal [ "failed", 1 ], [ left.reload.status, @class.joined ]
    end
  end

  test "money taken for a month that was given up goes back" do
    with_payments do |fake|
      subscribe
      paid = month("2026-12-01")
      paid.update!(status: "failed")
      2.times { GroupClasses::PayMonth.settle(paid, now: now) }
      assert_equal [ 10_800 ], paid.card_refunds.pluck(:amount_cents)
      assert_equal 1, fake.captured.size
    end
  end

  test "a class with both: the subscriber counts towards the size, and only the other is charged for it" do
    give_card(users(:priya))
    with_payments do |fake|
      subscribe
      join(:priya)
      assert_equal 2, @class.counted
      expected = Coach::ExpectedEarnings.new(coach, now: now).classes(@class.starts_at..@class.starts_at).sole.last
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 10_800, 6000 ], fake.captured.map(&:last)
      assert_equal expected, CoachEarning.where(group_class_place: @class.places).sum(:amount_cents)
    end
  end

  test "a new weekly class gets no monthly price, and anyone joining pays for each class" do
    made = make_weekly(starts_at: "2026-12-17T08:00:00+08:00", monthly_price_cents: 18_000)
    assert_nil made.group_class_series.monthly_price_cents
    with_payments do |fake|
      join
      assert_equal [ [ 6000 ], [], false ], [ fake.held.map(&:last), ClassMonth.all.to_a, member.pays_monthly ]
    end
  end

  # Joshua, 12 Dec 2026: no card of a switched-off account is charged.
  test "an account switched off after its bank approved the month isn't charged, and gets no place" do
    with_payments do |fake|
      fake.needs_action = true
      month = subscribe
      intent = travel_to(now + 1.minute) { Payments::MonthApproval.new(month, users(:marcus), now: Time.current).start.fetch(:intent_id) }
      fake.approve(intent)
      users(:marcus).update_columns(switched_off_at: now)

      run_job(now + 5.minutes)
      assert_empty fake.captured
      assert_empty fake.held
      assert_equal [ 0, "failed", "account_switched_off" ], [ @class.joined, month("2026-12-01").status, month("2026-12-01").failure_code ]
    end
  end
end
