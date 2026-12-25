require "test_helper"

# Monthly payments are taken out of group classes (spec, "Paying", Joshua, 11 Dec 2026): a class is paid
# for each time. Nobody can start paying monthly, and a student who paid a month before the change
# (give_month) keeps it to its end, then keeps the place and pays for each class.
# The class is 1 hour every Wednesday at 8:00 am from 16 Dec 2026, at S$60 a student: December has 3
# Wednesdays left, paid for at S$36 each, and the week of 6 Jan is made already.
class GroupClasses::MonthlyTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def marcus = learners(:marcus)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @class = make_weekly
    @series = @class.group_class_series
    # The price the coach had set for a month, before the change.
    @series.update!(monthly_price_cents: 18_000)
    give_card(users(:marcus))
  end

  def make_weekly(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 1, title: "Beginners' clinic",
               rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  # Paying for each class.
  def join(user = :marcus, at: now)
    travel_to(at) { GroupClasses::Join.new(@class, users(user), now: at, myself: true).call }
  end

  # Marcus paid for what is left of December before the change: S$108 for its 3 classes.
  def paid_december(status: "paid")
    travel_to(now) { give_month(@series, learner: marcus, payer: users(:marcus), now: now, status: status) }
  end

  def week(date) = @series.group_classes.find_by!(starts_at: t("#{date} 08:00"))
  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }

  # January's classes are made before the 1st, as every week's are.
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

  test "the coach's income statement has what a class took of the month Marcus paid for, not only what reached the coach" do
    with_payments do
      paid_december
      december = ->(at) { Coach::IncomeStatement.new(coach, year: "2026", now: t(at)).months.last }
      before = december["2026-12-16 07:00"]
      run_job(t("2026-12-16 09:05"))
      after = december["2026-12-16 09:10"]
      # S$108 for 3 classes.
      assert_equal [ 3_600, earned.sole ], [ after.paid - before.paid, after.received - before.received ]
      assert_operator earned.sole, :<, 3_600
    end
  end

  test "nobody can start paying monthly: a monthly price isn't read from the coach, and joining pays for each class" do
    assert_nil make_weekly(starts_at: "2026-12-18T08:00:00+08:00", monthly_price_cents: 18_000).group_class_series.monthly_price_cents
    with_payments do |fake|
      assert_equal :joined, join.status
      assert_equal [ 6000 ], fake.held.map(&:last), "held for the class, as for any class within 6 days"
      assert_equal [ [ false ], false, 0 ], [ GroupClassPlace.where(learner: marcus).pluck(:monthly).uniq, member.pays_monthly, ClassMonth.count ]
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 6000 ], fake.captured.map(&:last)
      assert_equal [ 5684 ], CoachEarning.where(source: "class_charge").pluck(:amount_cents), "S$60 less 3.6% and S$1"
    end
  end

  test "a month already paid runs to its end: no class of it is held or charged, and the coach gets each class's part" do
    with_payments do |fake|
      paid_december
      run_job(t("2026-12-14 08:00"))
      assert_empty fake.held, "no class of December is held for"
      run_job(t("2026-12-16 08:55"))
      assert_empty earned
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 3403 ], earned
      run_job(t("2026-12-30 09:05"))
      assert_equal [ 3403, 3403, 3403 ], earned
      assert_equal [ 10_800 ], fake.captured.map(&:last), "only what was paid before"
      assert_empty CoachEarning.where(source: "class_charge")
      assert_empty CardRefund.all
    end
  end

  test "no new month is taken: the student keeps the place and pays for each class after the month" do
    with_payments do |fake|
      paid_december
      run_job(t("2026-12-14 08:00"))
      january = week("2027-01-06").places.find_by!(learner: marcus)
      assert_equal [ false, "confirmed", true ], [ january.monthly, january.status, member.pays_monthly ], "6 Jan isn't paid for by December"
      assert_equal [ true ], GroupClassPlace.where(learner: marcus).where.not(id: january.id).pluck(:monthly).uniq

      start_january
      run_job(t("2027-01-01 00:10"))
      assert_equal [ 10_800 ], fake.captured.map(&:last), "nothing is taken on the 1st"
      assert_equal [ 6000 ], fake.held.map(&:last), "the hold for 6 Jan, 6 days before it"
      assert_equal [ "confirmed", false ], [ member.status, member.pays_monthly ]
      assert_empty ClassMonth.where(month: Date.new(2027, 1, 1))
      assert_empty Notification.where(kind: %w[class_month_unpaid class_month_lost class_place_lost])
      assert_equal [ false ], @series.group_classes.where("starts_at > ?", t("2027-01-01 00:00")).flat_map { _1.places.pluck(:monthly) }.uniq

      run_job(t("2027-01-06 09:00"))
      assert_equal [ 10_800, 6000 ], fake.captured.map(&:last), "6 Jan is charged as a class"
      assert_equal [ 5684 ], CoachEarning.where(source: "class_charge").pluck(:amount_cents)
      run_job(t("2027-01-06 09:05"))
      assert_equal [ 2, 3 ], [ fake.captured.size, earned.size ], "nothing twice"
    end
  end

  # Joshua's small choice 17: a notice before the first hold for a class no paid month covers. 6 Jan is
  # held on Thu 31 Dec at 8:00 am, so it is told from Mon 28 Dec at 8:00 am.
  test "the payer is told once, 3 days before the first hold for a class the month doesn't cover" do
    with_payments do |fake|
      paid_december
      run_job(t("2026-12-28 07:55"))
      assert_empty told(:marcus, "class_month_ending")
      3.times { |i| run_job(t("2026-12-28 08:00") + (i * 5).minutes) }
      note = told(:marcus, "class_month_ending").sole
      assert_empty fake.held, "told before anything is held"
      assert_equal [ week("2027-01-06").id, 6000, "2026-12-31", @series.id, marcus.id ],
                   note.data.values_at("group_class_id", "amount_cents", "hold_on", "group_class_series_id", "learner_id")
      assert_equal [ "You pay for each class from Wed 6 Jan", "student" ], [ note.title, note.side ]
      assert_includes note.body, "We hold S$60 on your card on Thu 31 Dec."
      assert_not Emails::Urgent::KINDS.include?(note.kind) || Emails::UrgentClass::KINDS.include?(note.kind), "it isn't emailed"

      run_job(t("2026-12-31 08:00"))
      assert_equal [ 6000 ], fake.held.map(&:last), "what the notice said, on the day it said"
      start_january
      run_job(t("2027-01-06 09:05"))
      run_job(t("2027-01-07 08:05"))
      assert_equal 1, told(:marcus, "class_month_ending").count, "the later classes are held with nothing more said"
      assert_equal 1, fake.held.size
    end
  end

  test "a late job tells first and holds after, in the same run, and says the hold is now" do
    with_payments do |fake|
      paid_december
      run_job(t("2026-12-14 08:00"))
      told_when_held = nil
      fake.define_singleton_method(:confirm_hold) do |*args, **options|
        told_when_held = Notification.where(kind: "class_month_ending").count
        super(*args, **options)
      end
      run_job(t("2027-01-02 09:00"))
      assert_equal [ 6000 ], fake.held.map(&:last)
      assert_equal 1, told_when_held
      note = told(:marcus, "class_month_ending").sole
      assert_nil note.data["hold_on"]
      assert_includes note.body, "We hold S$60 on your card now."
      run_job(t("2027-01-02 09:05"))
      assert_equal 1, told(:marcus, "class_month_ending").count
    end
  end

  test "each student of one payer has a notice of their own; someone who never paid a month has none" do
    give_card(users(:priya))
    give_card(users(:lisa))
    with_payments do
      paid_december
      [ learners(:chloe), Learner.create!(name: "Ethan") ].each do |child|
        travel_to(now) { give_month(@series, learner: child, payer: users(:lisa), now: now) }
      end
      join(:priya)
      2.times { run_job(t("2026-12-28 09:00")) }
      assert_equal %w[Chloe Ethan], told(:lisa, "class_month_ending").map { _1.data["learner_name"] }.sort
      assert_equal 1, told(:marcus, "class_month_ending").count
      assert_empty told(:priya, "class_month_ending")
    end
  end

  test "someone who pays for a class singly since that month isn't told of a later one" do
    with_payments do
      paid_december
      # 6 Jan was given up in December and joined again in January, so it is held on joining.
      jan = week("2027-01-06")
      travel_to(t("2026-12-20 09:00")) do
        GroupClasses::Leave.new(jan, users(:marcus), learner_id: marcus.id, scope: "this_class", now: Time.current).call
      end
      start_january
      @class = jan
      join(at: t("2027-01-02 09:00"))
      assert_equal [ jan ], CardPayment.where(status: "held").map { _1.group_class_place.group_class }
      run_job(t("2027-01-04 09:00"))
      assert_empty told(:marcus, "class_month_ending"), "held: from 13 Jan would be wrong"
      run_job(t("2027-01-06 09:05"))
      run_job(t("2027-01-11 09:00"))
      assert_empty told(:marcus, "class_month_ending"), "charged"
    end
  end

  test "the notice never names a class held before the month was paid" do
    with_payments do
      join
      run_job(t("2026-12-31 09:00"))
      travel_to(t("2026-12-31 10:00")) { give_month(@series, learner: learners(:marcus), payer: users(:marcus), now: Time.current) }
      2.times { |i| run_job(t("2026-12-31 10:05") + (i * 5).minutes) }
      assert_equal [ "6 Jan" ], CardPayment.where(status: "held").map { _1.group_class_place.group_class.starts_at.in_time_zone.strftime("%-d %b") }
      assert_empty told(:marcus, "class_month_ending")
    end
  end

  test "a payer who was never set up to pay by card is told nothing" do
    with_payments do
      paid_december
      customer = users(:marcus).airwallex_customer_id
      users(:marcus).update_columns(airwallex_customer_id: nil)
      # The first run ends the month's cover of 6 Jan; the notice is due from the next.
      2.times { run_job(t("2026-12-28 09:00")) }
      assert_empty told(:marcus, "class_month_ending")
      users(:marcus).update_columns(airwallex_customer_id: customer)
      run_job(t("2026-12-28 09:05"))
      assert_equal 1, told(:marcus, "class_month_ending").count
    end
  end

  test "someone who paid singly before that month is still told when it ends" do
    with_payments do
      join
      run_job(t("2026-12-16 09:05"))
      assert_equal 1, CardPayment.where(status: "charged").count
      travel_to(t("2026-12-17 10:00")) { give_month(@series, learner: marcus, payer: users(:marcus), now: Time.current) }
      2.times { run_job(t("2026-12-28 09:00")) }
      assert_equal 1, told(:marcus, "class_month_ending").count
    end
  end

  test "nobody whose account is switched off or closed is told, and one switched on again is" do
    with_payments do |fake|
      paid_december
      %i[switched_off_at closed_at].each do |column|
        users(:marcus).update_columns(column => t("2026-12-27 10:00"))
        run_job(t("2026-12-28 09:00"))
        users(:marcus).update_columns(column => nil)
        assert_empty told(:marcus, "class_month_ending"), column.to_s
      end
      assert_empty fake.held
      run_job(t("2026-12-29 09:00"))
      assert_equal 1, told(:marcus, "class_month_ending").count
    end
  end

  test "someone who cancels the entire series isn't told: nothing more is held" do
    with_payments do
      paid_december
      stop
      run_job(t("2026-12-28 09:00"))
      assert_empty told(:marcus, "class_month_ending")
      # Back in January as anyone who joins: the page said what is held, and the month is long done with.
      run_job(t("2027-01-01 00:05"))
      @class = travel_to(t("2027-01-02 09:00")) { GroupClasses::ExtendWeekly.new(@series, now: Time.current).call && week("2027-01-13") }
      join(at: t("2027-01-02 09:00"))
      run_job(t("2027-01-04 09:00"))
      assert_equal "confirmed", member.status
      assert_empty told(:marcus, "class_month_ending")
    end
  end

  test "a week the other parent added isn't the payer's first: Lisa is told of hers, Tom of nothing" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    chloe = learners(:chloe)
    [ tom, users(:lisa) ].each { give_card(_1) }
    with_payments do
      travel_to(now) do
        ParentLinks.accept(ParentLinks.create(users(:lisa), chloe, now: now), tom, now: now)
        give_month(@series, learner: chloe, payer: users(:lisa), now: now)
      end
      january = week("2027-01-06")
      travel_to(t("2026-12-20 09:00")) do
        GroupClasses::ExtendWeekly.new(@series, now: Time.current).call
        GroupClasses::Leave.new(january, users(:lisa), learner_id: chloe.id, scope: "this_class", now: Time.current).call
        GroupClasses::Join.new(january, tom, now: Time.current, child_names: [ "Chloe" ]).call
      end
      run_job(t("2026-12-28 09:00"))
      assert_empty Notification.where(kind: "class_month_ending")
      run_job(t("2027-01-04 09:00"))
      note = Notification.where(kind: "class_month_ending").sole
      assert_equal [ users(:lisa), week("2027-01-13").id, "2027-01-07" ], [ note.user, *note.data.values_at("group_class_id", "hold_on") ]
    end
  end

  test "a week of the paid month given up isn't refunded and costs nothing more, and the coach still gets its part" do
    with_payments do |fake|
      paid_december
      at = t("2026-12-16 07:00")
      travel_to(at) { GroupClasses::Leave.new(@class, users(:marcus), learner_id: marcus.id, scope: "this_class", now: at).call }
      assert_nil @class.places.sole.late_charge_cents
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 3403 ], earned
      assert_equal 1, fake.captured.size
    end
  end

  test "back for a week they gave up: the paid month covers it again, and nothing is held" do
    with_payments do |fake|
      paid_december
      at = t("2026-12-14 07:00")
      travel_to(at) { GroupClasses::Leave.new(@class, users(:marcus), learner_id: marcus.id, scope: "this_class", now: at).call }
      assert_equal :joined, join(at: at + 1.hour).status
      assert_equal [ "confirmed", true ], @class.places.sole.then { [ _1.status, _1.monthly ] }
      run_job(at + 2.hours)
      assert_empty fake.held
    end
  end

  test "a week the paid month doesn't cover, given up and joined again, is held for at once like any class" do
    with_payments do |fake|
      paid_december
      january = week("2027-01-06")
      at = t("2026-12-31 10:00")
      travel_to(at) do
        GroupClasses::Leave.new(january, users(:marcus), learner_id: marcus.id, scope: "this_class", now: at).call
        assert_equal :joined, GroupClasses::Join.new(january, users(:marcus), now: at, myself: true).call.status
      end
      assert_equal [ "confirmed", false ], january.places.find_by!(learner: marcus).then { [ _1.status, _1.monthly ] }
      assert_equal [ 6000 ], fake.held.map(&:last)
    end
  end

  test "a class of the paid month that the coach cancels goes back to the card, once" do
    with_payments do |fake|
      paid = paid_december
      cancel(week("2026-12-23"))
      assert_equal 3600, told(:marcus, "class_cancelled").sole.data["month_back_cents"]
      page = GroupClasses::Page.new(week("2026-12-23"), users(:marcus), now: t("2026-12-17 10:01"), one_week: true)
      assert_includes page.intro, "S$36 of the month you paid goes back to your card."
      run_job(t("2026-12-17 10:05"))
      refund = CardRefund.sole
      assert_equal [ 3600, paid ], [ refund.amount_cents, refund.class_month ]
      CardRefundsJob.perform_now
      assert_equal [ 3600 ], fake.refunds.values.map { _1[:amount_cents] }
      assert_empty told(:marcus, "refund_failed")
      run_job(t("2026-12-17 10:10"))
      start_january
      assert_equal 1, CardRefund.count
      run_job(t("2026-12-30 09:05"))
      assert_equal 2, earned.size, "nothing for the cancelled class"
    end
  end

  test "what goes back is never more than the month took from the card" do
    with_payments do
      # An earlier class that was cancelled had come off this month: two classes were paid for, not three.
      paid = paid_december
      paid.update!(amount_cents: 7200)
      %w[2026-12-16 2026-12-23 2026-12-30].each { cancel(week(_1), at: t("2026-12-14 10:00")) }
      run_job(t("2026-12-14 10:05"))
      assert_equal 7200, paid.card_refunds.sum(:amount_cents)
    end
  end

  test "weather gives nothing back, before the class or during it" do
    with_payments do
      paid_december
      cancel(@class, reason: "weather", at: t("2026-12-16 07:00"))
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 3403 ], earned
      assert_nil told(:marcus, "class_cancelled").sole.data["month_back_cents"]
      assert_empty CardRefund.all
    end
  end

  test "cancelling the entire series keeps the place to the end of the month paid for, and nothing more is charged" do
    with_payments do |fake|
      paid_december
      stop
      assert_equal Date.new(2026, 12, 31), member.leaves_on
      assert_equal "2026-12-31", told(:daniel, "class_left").sole.data["last_day"]
      assert_equal %w[confirmed confirmed confirmed cancelled],
                   @series.group_classes.order(:starts_at).map { |c| c.places.find_by!(learner: marcus).status }
      assert_equal "class_no_place", refusal { stop(at: t("2026-12-17 11:00")) }

      start_january
      assert_equal [ "cancelled", 1, [] ], [ member.status, fake.captured.size, fake.held ]
      assert_not week("2027-01-13").places.confirmed.exists?(learner: marcus)
    end
  end

  test "someone who cancelled the entire series is in the class through the last day they paid for" do
    with_payments do
      paid_december
      stop
      run_job(t("2026-12-31 20:00"))
      assert_equal "confirmed", member.status
      run_job(t("2027-01-01 00:05"))
      assert_equal "cancelled", member.status
    end
  end

  test "cancelling the entire series late, for a class after the paid month, costs what any late cancel costs" do
    with_payments do |fake|
      friday = make_weekly(starts_at: "2026-12-18T08:00:00+08:00")
      series = friday.group_class_series
      travel_to(now) { give_month(series, learner: marcus, payer: users(:marcus), now: now) }
      at = t("2026-12-31 10:00")
      travel_to(at) { GroupClasses::ExtendWeekly.new(series, now: at).call }
      # The first run moves 1 Jan's place, which December doesn't cover, to paying for each class; the next holds it.
      run_job(at)
      run_job(at + 5.minutes)
      new_year = series.group_classes.find_by!(starts_at: t("2027-01-01 08:00"))
      assert_equal [ false, [ 6000 ] ], [ new_year.places.find_by!(learner: marcus).monthly, fake.held.map(&:last) ]

      travel_to(at) { GroupClasses::Leave.new(new_year, users(:marcus), learner_id: marcus.id, scope: "every_week", now: at).call }
      assert_equal 6000, new_year.places.find_by!(learner: marcus).late_charge_cents, "1 Jan's window closed at 8 am on 31 Dec"
      assert_equal 6000, told(:daniel, "class_left").sole.data["late_charge_cents"]
      run_job(t("2027-01-01 09:05"))
      assert_equal 6000, fake.captured.last.last, "1 Jan's late cancel is taken from its hold"
    end
  end

  test "a month that wasn't paid on the 1st is dropped: nothing is taken, and the place is paid for each class" do
    with_payments do |fake|
      paid_december
      travel_to(t("2026-12-31 03:23")) { GroupClasses::ExtendWeekly.new(@series, now: Time.current).call }
      at = t("2027-01-01 00:02")
      january = travel_to(at) { give_month(@series, learner: marcus, payer: users(:marcus), now: at, status: "unpaid") }
      intent = travel_to(at) { Payments::MonthApproval.new(january, users(:marcus), now: at).start.fetch(:intent_id) }

      run_job(t("2027-01-01 00:05"))
      assert_equal [ "failed", "monthly_ended" ], [ january.reload.status, january.failure_code ]
      assert_includes fake.released, intent, "the payment they had opened is let go"
      assert_empty january.shares
      assert_equal [ "confirmed", false ], [ member.status, member.pays_monthly ]
      assert_equal [ false ], GroupClassPlace.confirmed.where(learner: marcus, group_class: @series.group_classes.where("starts_at > ?", at)).pluck(:monthly).uniq
      run_job(t("2027-01-01 00:10"))
      assert_equal [ [ 10_800 ], [ 6000 ] ], [ fake.captured.map(&:last), fake.held.map(&:last) ], "only the hold for 6 Jan's class"
      assert_empty Notification.where(kind: "class_month_lost")
    end
  end

  test "a payment the bank approved while the change went in is taken, and that month runs to its end" do
    with_payments do |fake|
      starting = paid_december(status: "starting")
      intent = travel_to(now + 1.minute) { Payments::MonthApproval.new(starting, users(:marcus), now: Time.current).start.fetch(:intent_id) }
      # They approved it and closed the page: the job finishes it.
      fake.approve(intent)
      run_job(now + 5.minutes)
      run_job(now + 10.minutes)
      assert_equal [ 1, [ 10_800 ] ], [ @class.joined, fake.captured.map(&:last) ]
      assert_equal [ true, true, true, false ], @series.group_classes.order(:starts_at).map { _1.places.find_by!(learner: marcus).monthly }
      assert_empty fake.held, "6 Jan's class is more than 6 days away"

      give_card(users(:priya))
      left = travel_to(now) { give_month(@series, learner: learners(:priya), payer: users(:priya), now: now, status: "starting") }
      run_job(now + 30.minutes)
      assert_equal [ "failed", 1 ], [ left.reload.status, @class.joined ]
    end
  end

  # Marcus's and Priya's months, or what comes of them, with the first of the two failing for no known reason.
  def with_two_months(status: "paid")
    give_card(users(:priya))
    travel_to(now) { %i[marcus priya].map { give_month(@series, learner: learners(_1), payer: users(_1), now: now, status: status) } }
  end

  # The service fails for one record (matched by the first thing it is given) while the block runs.
  def failing_for(service, method, bad, &)
    before = service.method(method)
    service.stub(method, ->(about, *rest, **with) { about == bad ? raise(KeyError) : before.call(about, *rest, **with) }) { capture_error_reports(KeyError, &) }
  end

  test "a month whose payment can't be read is reported and left as it is, and the next student's is taken" do
    with_payments do |fake|
      bad, good = with_two_months(status: "starting")
      [ bad, good ].each { |month| fake.approve(travel_to(now + 1.minute) { Payments::MonthApproval.new(month, month.payer, now: Time.current).start.fetch(:intent_id) }) }
      reports = failing_for(GroupClasses::PayMonth, :settle, bad) { run_job(now + 30.minutes) }
      assert_equal [ "month #{bad.id}" ], reports.map { _1.context[:class_month_not_finished] }
      assert_equal [ %w[starting paid], [ 10_800 ] ], [ [ bad, good ].map { _1.reload.status }, fake.captured.map(&:last) ]

      run_job(now + 35.minutes)
      assert_equal [ "paid", [ 10_800, 10_800 ] ], [ bad.reload.status, fake.captured.map(&:last) ]
    end
  end

  test "a month that can't be dropped is left with its student's places, and the next student pays for each class" do
    with_payments do |fake|
      bad, good = with_two_months(status: "unpaid")
      monthly = -> { [ bad, good ].map { |month| GroupClassPlace.confirmed.where(learner: month.learner).pluck(:monthly).uniq } }
      reports = failing_for(GroupClasses::PayMonth, :fail!, bad) { run_job(now + 5.minutes) }
      assert_equal [ "month #{bad.id}" ], reports.map { _1.context[:class_month_not_finished] }
      assert_equal [ %w[unpaid failed], [ [ true ], [ false ] ] ], [ [ bad, good ].map { _1.reload.status }, monthly.call ]
      assert_empty fake.held

      2.times { run_job(now + 10.minutes) }
      assert_equal [ "failed", [ [ false ], [ false ] ], 2 ], [ bad.reload.status, monthly.call, fake.held.size ]
    end
  end

  test "a class's part that can't be paid to the coach is reported, the next student's is paid, and each once" do
    with_payments do
      bad, = with_two_months
      bad_place = week("2026-12-16").places.find_by!(learner: bad.learner)
      create = CoachEarning.method(:create!)
      failing = ->(**with) { with[:group_class_place] == bad_place ? raise(KeyError) : create.call(**with) }
      reports = CoachEarning.stub(:create!, failing) { capture_error_reports(KeyError) { run_job(t("2026-12-16 09:05")) } }
      assert_equal [ [ "month #{bad.id}" ], [ 3403 ] ], [ reports.map { _1.context[:month_share_not_paid_to_coach] }, earned ]
      2.times { |i| run_job(t("2026-12-16 09:10") + (i * 5).minutes) }
      assert_equal [ 3403, 3403 ], earned
    end
  end

  test "a cancelled class's money that can't be sent back is reported, the next student's goes back, and each once" do
    with_payments do
      bad, good = with_two_months
      cancel(week("2026-12-23"))
      failing = Class.new { define_method(:before_create) { |refund| raise KeyError if refund.class_month_id == bad.id } }.new
      CardRefund.before_create(failing)
      reports = capture_error_reports(KeyError) { run_job(t("2026-12-17 10:05")) }
      assert_equal [ [ "month #{bad.id}" ], [ good ] ], [ reports.map { _1.context[:month_shares_not_sent_back] }, CardRefund.all.map(&:class_month) ]
      CardRefund.skip_callback(:create, :before, failing)
      2.times { |i| run_job(t("2026-12-17 10:10") + (i * 5).minutes) }
      assert_equal [ [ bad, 3600 ], [ good, 3600 ] ].sort_by { _1.first.id }, CardRefund.all.map { [ _1.class_month, _1.amount_cents ] }.sort_by { _1.first.id }
    ensure
      CardRefund.skip_callback(:create, :before, failing, raise: false) if failing
    end
  end

  test "someone who can't be told of their first hold has nothing held before they are, and the next student's goes on" do
    with_payments do |fake|
      with_two_months
      # January's place is paid for each class from here on.
      run_job(now + 5.minutes)
      at = t("2026-12-31 08:00")
      record = Notify.method(:record)
      failing = ->(user:, kind:, **with) { user == users(:marcus) && kind == "class_month_ending" ? raise(KeyError) : record.call(user: user, kind: kind, **with) }
      reports = Notify.stub(:record, failing) { capture_error_reports(KeyError) { run_job(at) } }
      assert_equal [ "User #{users(:marcus).id}" ], reports.map { _1.context[:not_told_of_first_hold] }
      held = -> { CardPayment.where(status: "held").map(&:payer).sort_by(&:id) }
      assert_equal [ [ users(:priya) ], 0 ], [ held.call, told(:marcus, "class_month_ending").count ]

      run_job(at + 5.minutes)
      assert_equal [ [ users(:marcus), users(:priya) ].sort_by(&:id), 1, 2 ], [ held.call, told(:marcus, "class_month_ending").count, fake.held.size ]
    end
  end

  test "someone paying for each class whose month the bank approved isn't charged for those classes too" do
    with_payments do |fake|
      join
      assert_equal [ 6000 ], fake.held.map(&:last)
      starting = paid_december(status: "starting")
      intent = travel_to(now + 1.minute) { Payments::MonthApproval.new(starting, users(:marcus), now: Time.current).start.fetch(:intent_id) }
      fake.approve(intent)
      run_job(now + 5.minutes)
      assert_equal [ [], [ 10_800 ] ], [ fake.held, fake.captured.map(&:last) ], "the hold on the class is let go"
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 10_800 ], fake.captured.map(&:last)
    end
  end

  test "money for a cancelled class of a paid month goes back until it is there, for the payer and for staff" do
    with_payments do
      paid_december
      cancel(week("2026-12-23"))
      run_job(t("2026-12-17 10:05"))
      said = lambda do
        place = GroupClassPlace.find(week("2026-12-23").places.find_by!(payer: users(:marcus)).id)
        [ Student::PaymentLine.new(place, users(:marcus)).call, Admin::ClassPlaceMoney.new(place).lines.sole.value ]
      end
      %w[starting sent].each do |status|
        CardRefund.sole.update!(status: status)
        assert_equal [ "Paid monthly, S$36 goes back to your card", "S$36 of December's payment, goes back to the card" ], said.call, status
      end
      CardRefund.sole.update!(status: "done")
      assert_equal [ "Paid monthly, S$36 went back to your card", "S$36 of December's payment, went back to the card" ], said.call
    end
  end

  test "the payer hears once that the money for a class of the paid month didn't go back" do
    with_payments do |fake|
      paid = paid_december
      cancel(week("2026-12-23"))
      run_job(t("2026-12-17 10:05"))
      fake.refuse_refund = true
      2.times do
        CardRefundsJob.perform_now
        assert_equal "failed", CardRefund.sole.status
        CardRefund.sole.update!(status: "starting")
      end
      notice = Notification.where(kind: "refund_failed").sole
      assert_equal [ users(:marcus), "Refund didn't go through",
                     "S$36 of what you paid for your place in #{@series.shown_title} in December couldn't be sent back to your card. HiCoach sorts that out.",
                     "/my/classes/#{week("2026-12-23").id}" ],
                   [ notice.user, notice.title, notice.body, Push::Words.for(notice).address ]
      by_hand = CardRefund.sole.tap { _1.update!(status: "failed", failure_reason: "S$20 #{CardRefund::BACK_BY_HAND}, so this wasn't sent") }
      why = "for now, because money from this payment already went back another way"
      assert_equal "isn't sent to your card #{why}", ClassMonth.find(paid.id).back_words
      place = week("2026-12-23").places.find_by!(payer: users(:marcus))
      assert_equal "Paid monthly, S$36 isn't sent #{why}", Student::PaymentLine.new(place, users(:marcus)).call
      # Another refund of the month that really failed is the one to say.
      other = paid.card_refunds.create!(amount_cents: 1000, status: "failed", failure_reason: "refused")
      assert_equal "couldn't be sent back to your card", ClassMonth.find(paid.id).back_words
      other.destroy!
      by_hand.update!(failure_reason: "refused")
      paid.reload.update!(learner: learners(:chloe))
      notice.update_columns(title: nil, body: nil)
      assert_includes Push::Words.for(notice).body, "for Chloe's place in"
    end
  end

  test "the payer hears that the money for a month given up didn't go back" do
    with_payments do |fake|
      paid = paid_december
      GroupClasses::PayMonth.fail!(paid, "abandoned", let_go: false)
      GroupClasses::PayMonth.settle(paid, now: now)
      fake.refuse_refund = true
      CardRefundsJob.perform_now
      notice = Notification.where(kind: "refund_failed").sole
      assert_equal [ users(:marcus), "The S$108 you paid for your place in #{@series.shown_title} in December couldn't be sent back to your card. HiCoach sorts that out.", "/my/home" ],
                   [ notice.user, notice.body, Push::Words.for(notice).address ]
    end
  end

  test "money taken for a month that was given up goes back" do
    with_payments do |fake|
      paid = paid_december
      paid.update!(status: "failed")
      2.times { GroupClasses::PayMonth.settle(paid, now: now) }
      assert_equal [ 10_800 ], paid.card_refunds.pluck(:amount_cents)
      assert_equal 1, fake.captured.size
    end
  end

  test "a class with both: the one with a paid month counts towards the size, and only the other is charged for it" do
    give_card(users(:priya))
    with_payments do |fake|
      paid_december
      join(:priya)
      assert_equal 2, @class.counted
      expected = Coach::ExpectedEarnings.new(coach, now: now).classes(@class.starts_at..@class.starts_at).sole.last
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 10_800, 6000 ], fake.captured.map(&:last)
      assert_equal expected, CoachEarning.where(group_class_place: @class.places).sum(:amount_cents)
    end
  end

  # The whole run, 12 Dec to 14 Jan, with the job every 3 hours: Marcus paid December before the change,
  # Priya pays for each class. Every class a student is in is paid for in exactly one way.
  test "over the change of month nobody pays for a class twice, and no class a student had goes unpaid" do
    give_card(users(:priya))
    with_payments do |fake|
      paid_december
      join(:priya)
      at = now
      while at < t("2027-01-14 00:00")
        at += 3.hours
        travel_to(at) do
          GroupClasses::ExtendWeekly.new(@series, now: at).call
          ClassPaymentsJob.perform_now
        end
        both = GroupClassPlace.where(id: ClassMonthShare.of_paid_months.select(:group_class_place_id))
                              .where(id: CardPayment.where(status: %w[held charged]).select(:group_class_place_id))
        assert_empty both, "at #{at}: a class of the paid month is held or charged for as well"
      end

      ended = @series.group_classes.where(ends_at: ..at).order(:starts_at)
      assert_equal %w[2026-12-16 2026-12-23 2026-12-30 2027-01-06 2027-01-13], ended.map { _1.starts_at.in_time_zone.to_date.iso8601 }
      paid = ended.map { |c| [ marcus, learners(:priya) ].map { |who| CoachEarning.where(group_class_place: c.places.find_by!(learner: who)).pluck(:source) } }
      assert_equal [ [ [ "class_month" ], [ "class_charge" ] ] ] * 3 + [ [ [ "class_charge" ], [ "class_charge" ] ] ] * 2, paid
      # Marcus: December once, then 6 and 13 Jan. Priya: all five classes. Each class at S$60, the rate for 2.
      assert_equal [ 10_800 + 2 * 6000, 5 * 6000 ],
                   [ users(:marcus), users(:priya) ].map { |user| fake.captured.sum { |id, cents| payer_of(id) == user ? cents : 0 } }
      assert_empty fake.held
      assert_empty CardRefund.all
      assert_empty UnpaidCharge.all
    end
  end

  # Whose payment at the stand-in for Airwallex this is: a month's, or a place's.
  def payer_of(intent_id)
    (ClassMonth.find_by(intent_id: intent_id) || CardPayment.find_by!(intent_id: intent_id)).payer
  end

  # Joshua, 12 Dec 2026: no card of a switched-off account is charged.
  test "an account switched off after its bank approved the month isn't charged, and gets no place" do
    with_payments do |fake|
      starting = paid_december(status: "starting")
      intent = travel_to(now + 1.minute) { Payments::MonthApproval.new(starting, users(:marcus), now: Time.current).start.fetch(:intent_id) }
      fake.approve(intent)
      users(:marcus).update_columns(switched_off_at: now)

      run_job(now + 5.minutes)
      assert_empty fake.captured
      assert_empty fake.held
      assert_equal [ 0, "failed", "account_switched_off" ], [ @class.joined, starting.reload.status, starting.failure_code ]
    end
  end
end
