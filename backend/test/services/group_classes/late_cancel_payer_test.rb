require "test_helper"

# Lisa and Tom are both parents of Chloe. Lisa booked Chloe into a class and gave the place up late, so
# Lisa pays S$60 for it, held on Lisa's card. Tom then tries to take the place back with his own card.
# Until Chloe is really in the class again, the late cancellation is Lisa's (spec: "a late cancellation Tom
# makes on a lesson Lisa booked is charged to Lisa's card"); once she is, only Tom pays. The class is 1 hour
# on Wed 16 Dec at 8:00 am, needing 2, S$60 each for two. Free cancellation ends on Tue 15 Dec at 8:00 am.
class GroupClasses::LateCancelPayerTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  # The evening before the class, before the 8 pm check for too few students.
  def late = t("2026-12-15 12:00")
  def ended = t("2026-12-16 09:05")
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    @tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    travel_to(now) { ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), @tom, now: now) }
    [ lisa, @tom, users(:marcus), users(:priya), users(:sarah_koh) ].each { give_card(_1) }
  end

  # Both kinds of class, each with Chloe's place given up late by Lisa.
  def each_kind
    { "a one-off class" => {}, "a weekly class" => { repeats: true } }.each do |name, kind|
      ActiveRecord::Base.transaction(requires_new: true) do
        with_payments do |fake|
          lisa_leaves_late(**kind)
          yield fake, name
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  def lisa_leaves_late(others: [], by: lisa, **overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 3, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ] }.merge(overrides)
    @class = travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
    # Its check for too few students isn't what is tried here: it counts as done.
    GroupClass.update_all(night_checked_at: now)
    add(lisa, at: now, child_names: [ "Chloe" ])
    others.each { add(users(_1), at: now, myself: true) }
    @lisas = place
    leave(by, chloe)
    assert_equal [ true, 6000 ], [ @lisas.reload.late?, @lisas.late_charge_cents ] if others.size < 2
  end

  def add(user, at: late + 1.minute, **who)
    who = { child_names: [ "Chloe" ] } if who.empty?
    travel_to(at) { GroupClasses::Join.new(@class, user, now: at, **who).call }
  end

  def leave(user, learner, at: late)
    travel_to(at) { GroupClasses::Leave.new(@class, user, learner_id: learner.id, scope: "this_class", now: at).call }
  end

  def give(at: late + 2.minutes) = travel_to(at) { GiveClassPlacesJob.perform_now(@class.id) }
  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }
  # The place Chloe is in with, else the one given up late, else the last one asked for.
  def place
    places = @class.places.where(learner: chloe)
    places.confirmed.first || places.late.first || places.order(:created_at).last
  end
  def told(user, kind) = Notification.where(user: user, kind: kind)
  def said(user, kind) = Push::Words.for(told(user, kind).sole).body

  # Tom's bank approves at `at`; the block is what happens after he opened the approval and before he finished it.
  def approve(fake, tried, at:)
    intent = travel_to(at) { Payments::ClassApproval.new(tried, @tom, now: at).start.fetch(:intent_id) }
    yield if block_given?
    travel_to(at) do
      fake.approve(intent)
      Payments::ClassApproval.new(GroupClassPlace.find(tried.id), @tom, now: at).finish(intent)
    end
  end

  # What Lisa's Past list has of this class.
  def past_places = Student::History.new(lisa, now: ended).send(:places).where(group_class: @class)

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  # [name, cents] of what is on each card for this class.
  def money(status) = CardPayment.where(status: status).for_classes.includes(:payer).map { [ _1.payer.name.split.first, _1.charged_cents || _1.amount_cents ] }.sort

  # Nothing of Tom's try is left, and Lisa's late cancellation is what it was, to the end of the class.
  def assert_still_lisas(fake, name)
    assert_equal [ lisa, 6000, true ], [ place.payer, place.late_charge_cents, place.late? ], name
    assert_equal [ [ "Lisa", 6000 ] ], money("held"), name
    assert_equal 1, fake.held.size, "#{name}: nothing of Tom's is held at Airwallex"
    assert_empty told(lisa, "class_place_taken"), name
    run_job(ended)
    assert_equal [ [ "Lisa", 6000 ] ], money("charged"), name
    assert_empty UnpaidCharge.all, name
  end

  # Chloe is in the class on Tom's card, and Lisa pays nothing.
  def assert_toms(fake, name)
    assert_equal [ @tom, "confirmed", nil ], [ place.payer, place.status, place.late_charge_cents ], name
    assert_equal 1, @class.joined, name
    assert_equal "Tom took back Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am, so you pay nothing for it.", said(lisa, "class_place_taken"), name
    run_job(late + 1.hour)
    assert_equal [ [ "Tom", 6000 ] ], money("held"), "#{name}: Lisa's hold is let go once Chloe is back"
    assert_equal 1, fake.held.size, name
    run_job(ended)
    assert_equal [ [ "Tom", 6000 ] ], money("charged"), name
    assert_empty UnpaidCharge.all, name
  end

  test "Tom's card is declined: Lisa still pays, and her hold stays" do
    each_kind do |fake, name|
      fake.decline_with = "issuer_declined"
      2.times { assert_equal "card_declined", refusal { add(@tom) }, name }
      fake.decline_with = nil
      assert_still_lisas(fake, name)
    end
  end

  test "Airwallex can't be reached while Tom tries: Lisa still pays" do
    each_kind do |fake, name|
      fake.down = true
      assert_equal "card_hold_unavailable", refusal { add(@tom) }, name
      fake.down = false
      run_job(late + 5.minutes)
      assert_still_lisas(fake, name)
    end
  end

  test "Tom's bank wants to approve it and he never does: Lisa's all the while, and after he is let go" do
    each_kind do |fake, name|
      fake.needs_action = true
      assert_equal :needs_approval, add(@tom).status, name
      assert_equal [ lisa, true, [ [ "Lisa", 6000 ] ] ], [ place.payer, place.late?, money("held") ], "#{name}: while the bank waits"
      assert_equal 1, @class.counted, "#{name}: Lisa's late place still counts towards the class size"
      run_job(late + 30.minutes)
      assert_empty CardPayment.where(status: "needs_action"), name
      assert_empty GroupClassPlace.paying, name
      assert_still_lisas(fake, name)
    end
  end

  test "the class ends with Tom's try unfinished: Lisa is charged, once" do
    each_kind do |fake, name|
      fake.needs_action = true
      add(@tom)
      assert_still_lisas(fake, name)
    end
  end

  test "Tom takes the place back: he pays, Lisa pays nothing and is told" do
    each_kind do |fake, name|
      assert_equal :joined, add(@tom).status, name
      assert_toms(fake, name)
    end
  end

  test "Tom's bank approves: only then is the place his" do
    each_kind do |fake, name|
      fake.needs_action = true
      tried = add(@tom).place
      fake.needs_action = false
      approve(fake, tried, at: late + 5.minutes)
      assert_toms(fake, name)
    end
  end

  test "declined first, then with a card that works: the place is Tom's" do
    each_kind do |fake, name|
      fake.decline_with = "issuer_declined"
      refusal { add(@tom) }
      fake.decline_with = nil
      assert_equal :joined, add(@tom, at: late + 3.minutes).status, name
      assert_toms(fake, name)
    end
  end

  test "Chloe back and a new child, whose card is declined: neither is in, and Lisa still pays" do
    each_kind do |fake, name|
      holds = 0
      fake.define_singleton_method(:confirm_hold) do |*args, **options|
        self.decline_with = "issuer_declined" if (holds += 1) == 2
        super(*args, **options)
      end
      assert_equal "card_declined", refusal { add(@tom, child_names: [ "Chloe", "Max" ], child_birth_years: [ nil, 2018 ]) }, name
      fake.decline_with = nil
      assert_equal 2, holds, name
      assert_still_lisas(fake, name)
    end
  end

  test "the class fills up while Tom's bank is asked: his money is let go; Lisa pays nothing, as her place was taken" do
    with_payments do |fake|
      lisa_leaves_late(capacity: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ])
      fake.needs_action = true
      tried = add(@tom).place
      fake.needs_action = false
      add(users(:marcus), at: late + 2.minutes, myself: true)
      assert_equal [ lisa, true, [ [ "Lisa", 6000 ], [ "Marcus", 6000 ] ] ], [ place.payer, place.late?, money("held") ], "one place is still free"
      add(users(:priya), at: late + 3.minutes, myself: true)
      assert_equal "Someone else took Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am, so you pay nothing for it.",
                   said(lisa, "class_place_taken")
      assert_equal "class_full", refusal { approve(fake, tried, at: late + 5.minutes) }
      run_job(late + 10.minutes)
      assert_equal [ [ "Marcus", 6000 ], [ "Priya", 6000 ] ], money("held")
      assert_equal [ [ "cancelled", nil ] ], @class.places.where(learner: chloe).pluck(:status, :late_charge_cents).uniq
      run_job(ended)
      assert_equal [ [ "Marcus", 6000 ], [ "Priya", 6000 ] ], money("charged")
    end
  end

  test "another booking takes the time while Tom's bank is asked: nobody pays, and Lisa is told once" do
    with_payments do |fake|
      lisa_leaves_late
      fake.needs_action = true
      tried = add(@tom).place
      fake.needs_action = false
      travel_to(late + 2.minutes) do
        create_confirmed(learner: :marcus, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
        Requests::DeclineCompeting.call(coach, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), except: [], now: Time.current)
      end
      approve(fake, tried, at: late + 5.minutes)
      assert_equal "taken", @class.reload.status
      run_job(late + 10.minutes)
      assert_equal 1, told(lisa, "class_place_taken").count
      assert_empty fake.held
      run_job(ended)
      assert_empty fake.captured
    end
  end

  test "the coach cancels the class while Tom's bank is asked: nobody pays, and Lisa is told" do
    each_kind do |fake, name|
      fake.needs_action = true
      tried = add(@tom).place
      fake.needs_action = false
      code = refusal do
        approve(fake, tried, at: late + 5.minutes) do
          travel_to(late + 5.minutes) { GroupClasses::Cancel.new(coach, @class, scope: "this_class", reason: "other", now: Time.current).call }
        end
      end
      assert_equal "class_closed", code, name
      run_job(late + 10.minutes)
      assert_empty fake.held, name
      assert_equal [ 1, 0 ], [ lisa, @tom ].map { told(_1, "class_cancelled").count }, name
    end
  end

  test "Lisa takes the place back herself while Tom's bank is asked: it is hers, and nothing of Tom's is kept" do
    each_kind do |fake, name|
      fake.needs_action = true
      tried = add(@tom).place
      fake.needs_action = false
      approve(fake, tried, at: late + 5.minutes) { add(lisa, at: late + 5.minutes) }
      assert_equal [ lisa, "confirmed" ], [ place.payer, place.status ], name
      assert_empty GroupClassPlace.paying, name
      run_job(late + 10.minutes)
      assert_equal [ [ "Lisa", 6000 ] ], money("held"), name
      run_job(ended)
      assert_equal [ [ "Lisa", 6000 ] ], money("charged"), name
    end
  end

  test "Lisa takes Chloe's place back with a new child whose card is declined: her hold for the late one stays" do
    each_kind do |fake, name|
      fake.decline_with = "issuer_declined"
      hold = place.card_payments.sole
      assert_equal "card_declined", refusal { add(lisa, child_names: [ "Chloe", "Max" ], child_birth_years: [ nil, 2018 ]) }, name
      fake.decline_with = nil
      assert_equal [ "held", [] ], [ hold.reload.status, fake.released ], name
      assert_still_lisas(fake, name)
    end
  end

  test "the class ends while Lisa's own try with a new child waits for the bank: she pays for the late place, once" do
    each_kind do |fake, name|
      fake.needs_action = true
      assert_equal :needs_approval, add(lisa, child_names: [ "Chloe", "Max" ], child_birth_years: [ nil, 2018 ]).status, name
      fake.needs_action = false
      assert_equal 1, @class.counted, "#{name}: her late place still counts while she tries"
      run_job(ended)
      run_job(ended + 20.minutes)
      assert_equal [ [ "Lisa", 6000 ] ], money("charged"), name
      assert_empty GroupClassPlace.paying, name
      assert_empty CardPayment.open, name
    end
  end

  test "Tom's account is switched off while his bank is asked: Lisa still pays" do
    each_kind do |fake, name|
      fake.needs_action = true
      add(@tom)
      travel_to(late + 2.minutes) do
        @tom.reload.update!(switched_off_at: Time.current)
        SwitchedOff.sweep(now: Time.current)
      end
      run_job(late + 5.minutes)
      assert_empty GroupClassPlace.paying, name
      assert_still_lisas(fake, name)
      assert_equal [ lisa ], past_places.map(&:payer), "#{name}: her Past list has the one she paid for"
    end
  end

  test "Tom gives the place up late too: it is his to pay, and when Lisa takes it back only she pays" do
    each_kind do |fake, name|
      add(@tom)
      leave(@tom, chloe, at: late + 10.minutes)
      assert_equal [ @tom, true ], [ place.payer, place.late? ], name
      run_job(late + 15.minutes)
      fake.decline_with = "issuer_declined"
      assert_equal "card_declined", refusal { add(lisa, at: late + 20.minutes) }, name
      fake.decline_with = nil
      assert_equal [ @tom, true ], [ place.payer, place.late? ], "#{name}: her card was declined, so it is still his"
      add(lisa, at: late + 30.minutes)
      run_job(late + 1.hour)
      assert_equal [ [ "Lisa", 6000 ] ], money("held"), name
      run_job(ended)
      assert_equal [ [ "Lisa", 6000 ] ], money("charged"), name
    end
  end

  test "a place Tom gave up late for Lisa is hers to pay too, whatever his next try does" do
    with_payments do |fake|
      lisa_leaves_late(by: @tom)
      fake.decline_with = "issuer_declined"
      refusal { add(@tom) }
      assert_still_lisas(fake, "given up by Tom")
    end
  end

  test "the waiting list, Tom's card declined: he is off the list, and Lisa still pays" do
    each_list do |fake, name|
      fake.decline_with = "issuer_declined"
      give
      assert_equal "declined", told(@tom, "class_place_missed").sole.data["reason"], name
      fake.decline_with = nil
      assert_still_lisas(fake, name)
    end
  end

  test "the waiting list, Tom's bank wants to approve it, too late to ask: Lisa still pays" do
    each_list do |fake, name|
      fake.needs_action = true
      give
      assert_equal "approval", told(@tom, "class_place_missed").sole.data["reason"], name
      assert_still_lisas(fake, name)
    end
  end

  test "the waiting list, Airwallex can't be reached: Lisa's meanwhile, and Tom's once it can" do
    each_list do |fake, name|
      fake.down = true
      give
      assert_equal [ lisa, true ], [ place.payer, place.late? ], name
      fake.down = false
      give(at: late + 10.minutes)
      assert_toms(fake, name)
    end
  end

  test "the waiting list, Tom leaves it while his card is held: Lisa still pays" do
    each_list do |fake, name|
      list = @class
      tom = @tom
      child = chloe
      fake.define_singleton_method(:confirm_hold) do |*args, **options|
        GroupClasses::WaitingList.leave(list, tom, child.id, now: Time.current)
        super(*args, **options)
      end
      give
      assert_still_lisas(fake, name)
    end
  end

  test "the waiting list gives Tom the place: he pays, and Lisa pays nothing and is told" do
    each_list do |fake, name|
      give
      assert_equal 1, told(@tom, "class_place_given").count, name
      assert_toms(fake, name)
    end
  end

  # As each_kind, with Tom's wait for Chloe in line for the place Lisa gave up.
  def each_list
    each_kind do |fake, name|
      GroupClassWait.create!(group_class: @class, learner: chloe, payer: @tom, way: "automatic", created_at: late + 1.minute)
      yield fake, "the list of #{name}"
    end
  end

  test "a holiday taken off after Tom took the place back leaves the place his" do
    with_payments do
      lisa_leaves_late(repeats: true)
      holiday = StudentHoliday.create!(learner: chloe, starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), set_by: lisa,
                                       created_at: late - 1.minute)
      add(@tom)
      travel_to(t("2026-12-14 09:00")) { StudentHolidays::Change.new(holiday, by: lisa, now: Time.current).call }
      assert_equal [ @tom, "confirmed" ], [ place.payer, place.status ]
      assert_equal 1, @class.joined
    end
  end

  test "Lisa's Past list has the class once" do
    with_payments do
      lisa_leaves_late
      add(@tom)
      run_job(ended)
      assert_equal [ @tom ], past_places.map(&:payer)
    end
  end
end
