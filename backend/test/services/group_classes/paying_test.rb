require "test_helper"

# Paying for a group class (spec, "Paying per class, the hold", Joshua, 11 Dec 2026). The class here
# is 1 hour on Wed 16 Dec at 8:00 am, for up to 4 and needing 2, at his figures: S$60 each for two,
# S$50 each for three, S$55 each for four. So S$60 is held for each place.
class GroupClasses::PayingTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  def join(group_class, user, at: now, **who)
    who = { myself: true } if who.empty?
    travel_to(at) { GroupClasses::Join.new(group_class, users(user), now: at, **who).call }
  end

  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  def earned(group_class) = CoachEarning.where(group_class_place: group_class.places)
  def told(user, kind) = Notification.where(user: users(user), kind: kind)
  def place_of(group_class, learner) = group_class.places.find_by!(learner: learners(learner))

  test "three students join: S$60 is held for each, and each is charged S$50 when the class ends" do
    group_class = make_class
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya sarah_koh].each { assert_equal :joined, join(group_class, _1).status }
      assert_equal [ 6000, 6000, 6000 ], fake.held.map(&:last)
      assert_equal 3, group_class.joined

      run_job(t("2026-12-16 08:59"))
      assert_empty fake.captured, "not before it ends"

      run_job(t("2026-12-16 09:00"))
      assert_equal [ 5000, 5000, 5000 ], fake.captured.map(&:last)
      assert_equal [ [ "class_charge", 4720 ] ] * 3, earned(group_class).map { [ _1.source, _1.amount_cents ] }
      assert_equal t("2026-12-16 09:00"), group_class.reload.settled_at

      run_job(t("2026-12-16 09:05"))
      assert_equal 3, fake.captured.size, "once only"
    end
  end

  test "while staff have stopped the cards a class that ends isn't charged, and once they let it go on it is, once" do
    group_class = make_class
    give_card(users(:priya))
    with_payments do |fake|
      join(group_class, :priya)
      pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now)
      run_job(t("2026-12-16 09:00"))
      assert_empty fake.captured

      pause.update!(ended_at: t("2026-12-16 20:00"))
      2.times { run_job(t("2026-12-16 20:05")) }
      assert_equal [ 1, 1 ], [ fake.captured.size, earned(group_class).count ]
    end
  end

  test "while staff have stopped the cards the hold of a class that was called off is let go" do
    group_class = make_class
    give_card(users(:priya))
    with_payments do
      join(group_class, :priya)
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: now)
      group_class.update!(status: "cancelled", cancelled_reason: "coach")
      run_job(now + 5.minutes)
      assert_equal "released", place_of(group_class, :priya).card_payments.sole.status
    end
  end

  test "once the class is over, the page of someone in it says that a late canceller still counted" do
    group_class = make_class
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
    reads = lambda do |user, at|
      Student::App::ClassScreen.new(group_class.reload, users(user), now: at).call.then { |screen| [ screen[:title], screen[:lines].join(" ") ] }
    end
    with_payments do
      %i[marcus priya sarah_koh].each { join(group_class, _1) }
      travel_to(t("2026-12-16 07:00")) do
        GroupClasses::Leave.new(group_class, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
      end
      ends = t("2026-12-16 09:00")
      line = "1 student cancelled late and still counted, so the price is the one for 3 students."
      assert_not_includes reads.(:priya, ends - 1.minute).last, line
      run_job(ends)
      assert_includes reads.(:priya, ends).last, "S$50 charged to your card. #{line}"
      # The one who cancelled late, and anyone with the link.
      assert_equal "This class has started", reads.(:marcus, ends - 1.minute).first
      assert_equal "This class has ended", reads.(:marcus, ends).first

      place_of(group_class, :marcus).update!(still_counts: false)
      assert_not_includes reads.(:priya, ends).last, "cancelled late"
    end
  end

  test "when three pay more each than two, the price with three is held, and two are charged theirs" do
    group_class = make_class(capacity: 3, rates: [ { students: 2, hourly_rate_cents: 5000 }, { students: 3, hourly_rate_cents: 6000 } ])
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      assert_equal [ 6000, 6000 ], fake.held.map(&:last)
      run_job(t("2026-12-16 09:00"))
      assert_equal [ 5000, 5000 ], fake.captured.map(&:last)
    end
  end

  test "a morning class, and staff had stopped the cards 24 hours before it: Marcus is told he has until 7 pm the evening before" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.needs_action = true
      run_job(t("2026-12-20 09:00"))
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: t("2026-12-21 18:00"), ended_at: t("2026-12-22 08:10"))
      2.times { |i| run_job(t("2026-12-22 08:15") + i.hours) }
      assert_equal "confirmed", place_of(group_class, :marcus).status
      assert_equal [ t("2026-12-22 08:00"), t("2026-12-22 19:00") ],
                   told(:marcus, "class_needs_approval").order(:created_at).map { Time.zone.parse(_1.data["approve_by"]) }
      run_job(t("2026-12-22 19:00"))
      assert_equal [ "cancelled", "not_approved" ], place_of(group_class, :marcus).values_at(:status, :cancelled_reason)
      assert_empty fake.captured
    end
  end

  # An evening class has no later time: the evening before, those who are paid for are counted.
  test "staff had stopped the cards as the time to approve a place ended: nobody reads that Marcus was late" do
    group_class = make_class(starts_at: "2026-12-23T20:30:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.needs_action = true
      run_job(t("2026-12-22 17:00"))
      Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: t("2026-12-22 18:00"), ended_at: t("2026-12-22 19:10"))
      run_job(t("2026-12-22 19:15"))
      assert_equal [ "cancelled", "approval_shut" ], place_of(group_class, :marcus).values_at(:status, :cancelled_reason)
      assert_includes told(:marcus, "class_place_lost").sole.body, "couldn't be approved while HiCoach was closed, so the place is given up. Nothing was charged."
      assert_includes told(:daniel, "class_place_lost").sole.body, "Marcus's payment couldn't be approved while HiCoach was closed, so Marcus's place in"
    end
  end

  # Its check for too few students is at 8 pm the evening before, which is sooner than 24 hours before it starts.
  test "an evening class: a place whose card isn't approved goes at 7 pm the evening before, an hour before who comes is counted" do
    group_class = make_class(starts_at: "2026-12-23T20:30:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.needs_action = true
      run_job(t("2026-12-22 18:59"))
      assert_equal [ t("2026-12-22 19:00") ], told(:marcus, "class_needs_approval").map { Time.zone.parse(_1.data["approve_by"]) }
      assert_equal "confirmed", place_of(group_class, :marcus).status
      run_job(t("2026-12-22 19:00"))
      assert_equal [ "cancelled", "not_approved" ], place_of(group_class, :marcus).values_at(:status, :cancelled_reason)
    end
  end

  test "once the class is over its page says so, and what was charged for each place" do
    group_class = make_class
    %i[lisa priya].each { give_card(users(_1)) }
    page = lambda do |user, at|
      screen = Student::App::ClassScreen.new(group_class.reload, users(user), now: at).call
      [ screen[:title], screen[:lines] ]
    end
    with_payments do
      join(group_class, :lisa, child_names: [ "Chloe" ])
      join(group_class, :priya)
      ends = t("2026-12-16 09:00")
      assert_equal "Your place is booked", page.(:priya, ends - 1.minute).first
      about = "Beginners' clinic with Daniel Reyes."
      assert_equal [ "This class has ended", [ about, "Not charged yet." ] ], page.(:priya, ends)
      run_job(ends)
      assert_equal [ "This class has ended", [ about, "S$60 charged to your card." ] ], page.(:priya, ends)
      assert_equal [ "This class has ended", [ about, "Chloe: S$60 charged to your card." ] ], page.(:lisa, ends)
    end
  end

  test "the page has the prices by class size until the class starts, then the one it came to, and none once it is over" do
    group_class = make_class
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
    with_payments do
      %i[marcus priya sarah_koh].each { join(group_class, _1) }
      screen = ->(at) { Student::App::ClassScreen.new(group_class.reload, users(:priya), now: at).call }
      price = ->(at) { screen.(at)[:rows].find { _1[:label] == "Price" }&.fetch(:value) }
      starts = t("2026-12-16 08:00")

      assert_equal "S$50 to S$60 each", price.(starts - 1.minute)
      assert_includes screen.(starts - 1.minute)[:notes].pluck(:label), "What each student pays"
      assert_match(/\ADaniel has been told\. You're in/, screen.(starts - 1.minute)[:lines].first)

      assert_equal "S$50 each", price.(starts)
      assert_empty screen.(starts)[:notes]
      assert_match(/\AYou're in/, screen.(starts)[:lines].first)

      assert_nil price.(starts + 1.hour), "what was paid is said above"
      assert_empty screen.(starts + 1.hour)[:notes]
    end
  end

  # The job's run and another one overlap: the other charges the class at the moment this one goes to
  # charge its first place, which is after this one read that the place wasn't charged yet.
  test "two runs charging one class at once take each place's money once, and nobody is recorded as owing" do
    group_class = make_class
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      ended = t("2026-12-16 09:00")
      settle = -> { GroupClasses::Settle.new(GroupClass.find(group_class.id), now: ended).call }
      real = Payments::ClassCharge.method(:new)
      other = settle
      other_first = lambda do |*args, **options|
        other, running = nil, other
        running&.call
        real.call(*args, **options)
      end
      travel_to(ended) { Payments::ClassCharge.stub(:new, other_first) { settle.call } }

      assert_equal [ 6000, 6000 ], fake.captured.map(&:last)
      assert_equal 2, earned(group_class).count
      assert_empty UnpaidCharge.where(group_class_place: group_class.places)
      assert_empty told(:marcus, "class_unpaid") + told(:priya, "class_unpaid")
    end
  end

  test "a place that fails is reported and left for the next run; the others in the class are charged, and nobody twice" do
    group_class = make_class
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      bad, good = group_class.places.order(:created_at, :id)
      reports = failing(Payments::ClassCharge, bad) { run_job(t("2026-12-16 09:00")) }
      assert_equal [ "GroupClassPlace #{bad.id}" ], reports.map { _1.context[:place_not_charged] }
      assert_equal %w[held charged], [ bad, good ].map { _1.card_payments.sole.status }
      assert_nil group_class.reload.settled_at

      2.times { run_job(t("2026-12-16 09:05")) }
      assert_equal %w[charged charged], [ bad, good ].map { _1.card_payments.sole.status }
      assert_equal [ 2, 2, t("2026-12-16 09:05") ], [ fake.captured.size, earned(group_class).count, group_class.reload.settled_at ]
    end
  end

  test "a class that fails, or a hold that can't be let go, is reported; the next class is charged and the next hold let go" do
    classes = [ make_class, make_class(starts_at: "2026-12-16T10:00:00+08:00") ].sort_by(&:id)
    given_up = [ make_class(starts_at: "2026-12-17T08:00:00+08:00"), make_class(starts_at: "2026-12-17T10:00:00+08:00") ]
    give_card(users(:marcus))
    with_payments do |fake|
      [ *classes, *given_up ].each { join(_1, :marcus) }
      GroupClassPlace.where(group_class: given_up).update_all(status: "cancelled")
      stuck, let_go = CardPayment.where(group_class_place: GroupClassPlace.where(group_class: given_up)).sort_by(&:id)
      reports = failing(Payments::ReleaseHold, stuck) { failing(GroupClasses::Settle, classes.first) { run_job(t("2026-12-16 11:00")) } }
      assert_equal [ "Payment #{stuck.id}" ], reports.filter_map { _1.context[:hold_not_released] }
      assert_equal [ nil, t("2026-12-16 11:00") ], classes.map { _1.reload.settled_at }
      assert_equal %w[held released], [ stuck, let_go ].map { _1.reload.status }

      run_job(t("2026-12-16 11:05"))
      assert_equal [ 2, "released" ], [ fake.captured.size, stuck.reload.status ]
    end
  end

  test "a place whose hold fails for no known reason keeps its place, also past the deadline, and the next one is held" do
    group_class = make_class(starts_at: "2026-12-20T08:00:00+08:00")
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      bad, good = group_class.places.sort_by(&:id)
      late = t("2026-12-19 12:00")
      reports = failing(Payments::ClassHold, bad) { run_job(late) }
      assert_equal [ "GroupClassPlace #{bad.id}" ], reports.map { _1.context[:place_not_held] }
      assert_equal [ %w[confirmed confirmed], [ good ] ], [ [ bad, good ].map { _1.reload.status }, CardPayment.all.map(&:group_class_place) ]

      run_job(late + 5.minutes)
      assert_equal [ "held", 2 ], [ bad.card_payments.sole.status, fake.held.size ]
    end
  end

  # What is reported while the service can't be made for this one record.
  def failing(service, bad, &)
    real = service.method(:new)
    service.stub(:new, ->(about, *rest, **with) { about == bad ? raise(KeyError) : real.call(about, *rest, **with) }) { capture_error_reports(KeyError, &) }
  end

  test "the coach's money is pending for 48 hours after the class, and counts for each student" do
    group_class = make_class
    %i[marcus priya].each { give_card(users(_1)) }
    before = Coach::StudentEarnings.new(coach).by_learner.fetch(learners(:marcus).id, 0)
    with_payments do
      %i[marcus priya].each { join(group_class, _1) }
      run_job(t("2026-12-16 09:00"))
    end
    # S$60 less 3.6% and S$1.
    mine = earned(group_class).order(:created_at).to_a
    assert_equal [ 5684, 5684 ], mine.map(&:amount_cents)
    assert_empty mine - Coach::Wallet.pending_earnings(coach, t("2026-12-18 08:59"))
    assert_empty mine & Coach::Wallet.available_earnings(coach, t("2026-12-18 08:59"))
    assert_empty mine - Coach::Wallet.available_earnings(coach, t("2026-12-18 09:00"))

    shown = Coach::Wallet.new(coach, now: t("2026-12-16 09:05")).call[:earnings].find { _1[:id] == place_earning(group_class, :marcus).id }
    assert_equal [ "Beginners' clinic, Marcus Tan", "2026-12-18" ], shown.values_at(:title, :available_on)
    assert_equal before + 5684, Coach::StudentEarnings.new(coach).by_learner[learners(:marcus).id]

    december = Coach::IncomeStatement.new(coach, year: "2026", now: t("2026-12-16 09:05")).months.last
    statement = earned(group_class).sum { |earning| earning.group_class_place.card_payments.sole.charged_cents }
    assert_equal 12_000, statement
    assert_operator december.fee, :>=, 632, "HiCoach's S$3.16 on each student's payment"
  end

  def place_earning(group_class, learner) = earned(group_class).find_by!(group_class_place: place_of(group_class, learner))

  test "joining needs a saved card, and an account that owes for a lesson can't join" do
    group_class = make_class
    with_payments do
      assert_equal "card_needed", refusal { join(group_class, :marcus) }
      give_card(users(:marcus))
      owed = UnpaidCharge.create!(lesson: lessons(:marcus_today), payer: users(:marcus), amount_cents: 8000, reason: "issuer_declined")
      assert_equal "payment_owed", refusal { join(group_class, :marcus) }
      owed.update!(paid_at: now)
      assert_equal :joined, join(group_class, :marcus).status
    end
  end

  test "with no card that can pay, the page says which place is lost and when, and that is what happens" do
    weeks = make_class(repeats: true).group_class_series.group_classes.order(:starts_at).to_a
    card = give_card(users(:marcus))
    with_payments do |fake|
      join(weeks.first, :marcus)
      ask = ->(at) { GroupClasses::Page.new(weeks.first.reload, users(:marcus), now: at).payments_waiting.map { [ _1.line, _1.button, _1.path ] } }
      assert_empty ask.(now)

      # This week's money is held already, so the next one is named. An expired card is tried 6 days before.
      card.update!(expiry_month: 11, expiry_year: 2026)
      assert_equal [ [ "Your card has expired. Change it by Thu 17 Dec, 8:00 am, or your place on Wed 23 Dec is given up if your bank says no. " \
                       "The weeks after it need a card too.", "Change your card", "/account/card" ] ], ask.(now)

      card.update!(status: "disabled")
      by = Payments::ClassHold.deadline(weeks.second)
      assert_equal [ [ "You have no card saved. Add one by #{Copy.day_time(by)}, or your place on Wed 23 Dec is given up. " \
                       "The weeks after it need a card too.", "Add a card", "/account/card" ] ], ask.(now)
      run_job(by - 1.minute)
      assert_equal "confirmed", place_of(weeks.second, :marcus).status
      run_job(by)
      assert_equal "cancelled", place_of(weeks.second, :marcus).status
      assert_includes ask.(by).first.first, "your place on Wed 30 Dec is given up"

      give_card(users(:marcus))
      assert_empty ask.(by)
      assert_equal 1, fake.captured.size
    end
  end

  test "an expired card the bank says no to gives up the place 6 days before, as the page said" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    card = give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      card.update!(expiry_month: 11, expiry_year: 2026)
      fake.decline_with = "card_expired"
      run_job(t("2026-12-17 07:55"))
      assert_equal "confirmed", place_of(group_class, :marcus).status
      run_job(t("2026-12-17 08:00"))
      assert_equal "cancelled", place_of(group_class, :marcus).status
    end
  end

  test "a declined card joins nobody and leaves nothing held; the card that works then joins everyone" do
    group_class = make_class
    give_card(lisa)
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      assert_equal "card_declined", refusal { join(group_class, :lisa, myself: true, child_names: [ "Chloe" ]) }
      assert_equal [ 0, [ "cancelled" ] ], [ group_class.joined, group_class.places.pluck(:status).uniq ]
      assert_empty CardPayment.open.for_classes
      assert_not Requests::TimeCheck.class_at?(coach, group_class.starts_at, group_class.ends_at), "the class holds no time"
      assert_empty told(:daniel, "class_joined")

      fake.decline_with = nil
      assert_equal :joined, join(group_class, :lisa, myself: true, child_names: [ "Chloe" ]).status
      assert_equal [ 2, [ 6000, 6000 ] ], [ group_class.joined, fake.held.map(&:last) ]
      assert_equal 1, told(:daniel, "class_joined").count
    end
  end

  test "when Airwallex can't be reached nobody joins" do
    group_class = make_class
    give_card(users(:marcus))
    with_payments do |fake|
      fake.down = true
      assert_equal "card_hold_unavailable", refusal { join(group_class, :marcus) }
      assert_equal 0, group_class.joined
    end
  end

  test "the bank wants to approve it: the place counts once every payment is approved" do
    group_class = make_class
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      result = join(group_class, :lisa, myself: true, child_names: [ "Chloe" ])
      assert_equal :needs_approval, result.status
      assert_equal 0, group_class.joined

      travel_to(now + 2.minutes) do
        first = Payments::ClassApproval.new(result.place, lisa, now: Time.current)
        assert_equal [ :join, 6000, nil ], [ first.reason, first.amount_cents, first.approve_by ]
        approve(fake, first)
        assert_equal 0, group_class.joined, "Chloe's payment is still to be approved"

        second = Payments::ClassApproval.new(first.next_place, lisa, now: Time.current)
        approve(fake, second)
        assert_nil second.next_place
      end
      assert_equal [ 2, [ 6000, 6000 ] ], [ group_class.joined, fake.held.map(&:last) ]
      assert_equal [ [ "Chloe", "Lisa Moh" ] ], told(:daniel, "class_joined").map { _1.data["learner_names"].sort }
      assert_not Payments::ClassApproval.new(result.place, users(:marcus), now: now).allowed?
    end
  end

  # Airwallex's form: the student's bank approves the payment the page started.
  def approve(fake, approval)
    intent = approval.start.fetch(:intent_id)
    fake.approve(intent)
    approval.finish(intent)
  end

  test "a class that filled up while the bank was asked takes nobody else, and the money is let go" do
    group_class = make_class(capacity: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ])
    %i[marcus priya sarah_koh].each { give_card(users(_1)) }
    with_payments do |fake|
      fake.needs_action = true
      place = join(group_class, :marcus).place
      fake.needs_action = false
      %i[priya sarah_koh].each { join(group_class, _1) }

      travel_to(now + 2.minutes) do
        approval = Payments::ClassApproval.new(place, users(:marcus), now: Time.current)
        refused = assert_raises(Requests::Refused) { approve(fake, approval) }
        assert_equal [ "class_full", "There's no place left in this class. Nothing is taken: what your bank approved is let go within a few minutes." ],
                     [ refused.code, refused.message ]
      end
      assert_equal [ 2, "cancelled", 2 ], [ group_class.joined, place.reload.status, fake.held.size ]
    end
  end

  test "a class cancelled while the bank was asked says that nothing is taken" do
    group_class = make_class
    give_card(users(:marcus))
    with_payments do |fake|
      fake.needs_action = true
      place = join(group_class, :marcus).place
      travel_to(now + 2.minutes) do
        approval = Payments::ClassApproval.new(place, users(:marcus), now: Time.current)
        intent = approval.start.fetch(:intent_id)
        GroupClasses::Cancel.new(group_class.coach_profile, group_class, scope: "this_class", now: Time.current).call
        fake.approve(intent)
        refused = assert_raises(Requests::Refused) { approval.finish(intent) }
        assert_equal "This class can't be joined any more. Nothing is taken: what your bank approved is let go within a few minutes.", refused.message
      end
      assert_empty fake.held
      assert_empty fake.captured
    end
  end

  test "joining that isn't finished is let go after 15 minutes; one approved and left is finished" do
    group_class = make_class
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      fake.needs_action = true
      left = join(group_class, :marcus).place
      approved = join(group_class, :priya).place
      fake.approve(approved.card_payments.sole.intent_id)
      travel_to(now + 1.minute) { Payments::Sync.new(approved.card_payments.sole, now: Time.current).call }

      run_job(now + 5.minutes)
      assert_equal %w[paying confirmed], [ left, approved ].map { _1.reload.status }

      run_job(now + 16.minutes)
      assert_equal %w[cancelled confirmed], [ left, approved ].map { _1.reload.status }
      assert_equal "released", left.card_payments.sole.status
    end
  end

  test "a later class holds nothing until 6 days before; a card declined then gives up only that place" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      assert_empty fake.held
      run_job(t("2026-12-17 07:55"))
      assert_empty fake.held

      # Marcus's card is held; Priya's isn't reached that run, and is declined in the next.
      place_of(group_class, :priya).update!(status: "cancelled")
      run_job(t("2026-12-17 08:00"))
      place_of(group_class, :priya).update!(status: "confirmed")
      fake.decline_with = "issuer_declined"
      run_job(t("2026-12-17 08:05"))

      assert_equal [ "confirmed", "cancelled" ], %i[marcus priya].map { place_of(group_class, _1).status }
      assert_equal [ "card", "open", 1 ], [ place_of(group_class, :priya).cancelled_reason, group_class.reload.status, group_class.joined ]
      assert_equal [ 1, 1 ], [ told(:priya, "class_place_lost").count, told(:daniel, "class_place_lost").count ]
      assert_empty told(:marcus, "class_place_lost")
      assert_equal 1, fake.held.size
    end
  end

  # M155. The class is at 8 am, so 7 pm the day before (an hour before the check for too few students) comes first.
  test "Airwallex out of reach at a place's deadline: it waits until an hour before the 8 pm check, and is never one of the 3" do
    series = make_class(repeats: true).group_class_series
    weeks = series.group_classes.order(:starts_at).to_a
    give_card(users(:marcus))
    with_payments do |fake|
      join(weeks.first, :marcus)
      fake.down = true
      deadline, last = Payments::ClassHold.deadline(weeks[1]), Payments::ClassHold.last_try(weeks[1])
      assert_equal [ weeks[1].starts_at - 24.hours, weeks[1].starts_at - 13.hours ], [ deadline, last ]
      run_job(deadline)
      run_job(last - 5.minutes)
      assert_equal "confirmed", place_of(weeks[1], :marcus).status

      weeks[1..3].each { run_job(Payments::ClassHold.last_try(_1)) }
      assert_equal [ "out_of_reach" ] * 3, weeks[1..3].map { place_of(_1, :marcus).cancelled_reason }
      assert series.members.confirmed.exists?(learner: learners(:marcus)), "still in the weekly class"

      student, coach = %i[marcus daniel].map { |name| told(name, "class_place_lost").order(:created_at).last.body }
      assert_match(/\AHiCoach couldn't reach the bank to hold the payment for your place in .+, so it's given up\. Nothing was charged, and nothing is wrong with your card\. You keep the other weeks\. You can join again if there is still space\.\z/, student)
      assert_match(/\AHiCoach couldn't reach the bank to hold Marcus's payment, so Marcus's place in .+ is given up\. Nothing was charged, and nothing is wrong with Marcus's card\. Marcus keeps the other weeks\.\z/, coach)
    end
  end

  test "Airwallex back in time, and the bank wants to approve a place: the student has until the last try" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.down = true
      deadline, last = Payments::ClassHold.deadline(group_class), Payments::ClassHold.last_try(group_class)
      [ t("2026-12-17 08:00"), deadline ].each { run_job(_1) }
      fake.down = false
      fake.needs_action = true
      run_job(deadline + 1.hour)
      run_job(last - 5.minutes)
      assert_equal "confirmed", place_of(group_class, :marcus).status
      assert_equal last, Time.zone.parse(told(:marcus, "class_needs_approval").sole.data["approve_by"])
      assert_equal last, Payments::ClassApproval.new(place_of(group_class, :marcus), users(:marcus), now: last - 5.minutes).approve_by
      run_job(last)
      assert_equal "cancelled", place_of(group_class, :marcus).status
    end
  end

  test "asked before a place's deadline, and the approval is opened again just after it: the old time stays" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.needs_action = true
      run_job(t("2026-12-17 08:00"))
      deadline = Payments::ClassHold.deadline(group_class)
      travel_to(deadline + 2.minutes) do
        approval = -> { Payments::ClassApproval.new(place_of(group_class, :marcus), users(:marcus), now: Time.current) }
        approval.call.start
        assert_equal deadline, approval.call.approve_by
      end
      run_job(deadline + 5.minutes)
      assert_equal "cancelled", place_of(group_class, :marcus).status
    end
  end

  test "the bank wants to approve a later class: the student is told once, and the place goes at the deadline" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.needs_action = true
      run_job(t("2026-12-17 08:00"))
      run_job(t("2026-12-17 08:05"))
      deadline = Payments::ClassHold.deadline(group_class)
      assert_equal [ deadline ], told(:marcus, "class_needs_approval").map { Time.zone.parse(_1.data["approve_by"]) }
      assert_operator deadline, :<=, t("2026-12-22 08:00")

      run_job(deadline - 5.minutes)
      assert_equal "confirmed", place_of(group_class, :marcus).status
      run_job(deadline)
      assert_equal "cancelled", place_of(group_class, :marcus).status
      run_job(deadline + 5.minutes)
      assert_empty CardPayment.open.for_classes
    end
  end

  def replace_card(user, at:)
    travel_to(at) do
      user.payment_cards.active.update_all(status: "replaced", replaced_at: at)
      give_card(user)
    end
  end

  test "a new card whose bank wants an approval too: the student is told again, once, for the class" do
    group_class = make_class(starts_at: "2026-12-23T08:00:00+08:00")
    give_card(marcus = users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      fake.needs_action = true
      2.times { run_job(t("2026-12-17 08:00")) }
      assert_equal 1, told(:marcus, "class_needs_approval").count

      replace_card(marcus, at: t("2026-12-17 08:30"))
      2.times { run_job(t("2026-12-17 08:35")) }
      assert_equal [ 2, 2 ], [ told(:marcus, "class_needs_approval").count, place_of(group_class, :marcus).card_payments.count ]
    end
  end

  test "a card replaced during the class while the bank wants approval on the old one: money already taken on it pays, and it is never owed" do
    group_class = make_class
    marcus = users(:marcus)
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      place = place_of(group_class, :marcus)
      payment = place.card_payments.sole
      payment.update!(status: "needs_action", held_at: nil)
      fake.intent_becomes(payment.intent_id, "SUCCEEDED")
      replace_card(marcus, at: t("2026-12-16 08:30"))

      2.times { run_job(t("2026-12-16 09:00")) }
      assert_equal [ [ payment.id, "charged", payment.amount_cents ] ], place.card_payments.pluck(:id, :status, :charged_cents)
      assert_nil place.reload.unpaid_charge
      assert_equal 1, CoachEarning.where(group_class_place: place).count
      assert_equal t("2026-12-16 09:00"), group_class.reload.settled_at
    end
  end

  test "a week lost to the card stays lost to it when joining again is declined too, and still counts towards the third time" do
    series = make_class(repeats: true).group_class_series
    weeks = series.group_classes.order(:starts_at).to_a
    give_card(users(:marcus))
    with_payments do |fake|
      join(weeks.first, :marcus)
      fake.decline_with = "issuer_declined"
      run_job(t("2026-12-18 09:00"))
      assert_equal "card_declined", refusal { join(weeks.second.reload, :marcus, at: t("2026-12-18 09:10")) }
      page = GroupClasses::Page.new(weeks.second.reload, users(:marcus), now: t("2026-12-18 09:10"))
      assert_includes page.intro, "The payment for your place on Wed 23 Dec couldn't be held, so you don't have that place. You keep the other weeks."
      run_job(t("2026-12-25 09:00"))
      run_job(t("2027-01-01 09:00"))
      assert_not series.members.confirmed.exists?(learner: learners(:marcus)), "the third time, out of the weekly class"

      # Joined again and the card is good: nothing is left of it.
      fake.decline_with = nil
      assert_equal :joined, join(weeks.second, :marcus, at: t("2026-12-18 09:20")).status
      assert_nil place_of(weeks.second, :marcus).cancelled_reason
    end
  end

  test "in a weekly class a declined card gives up that week, and the third time every later one" do
    series = make_class(repeats: true).group_class_series
    weeks = series.group_classes.order(:starts_at).to_a
    give_card(users(:marcus))
    with_payments do |fake|
      join(weeks.first, :marcus)
      assert_equal 1, fake.held.size, "only the week within 6 days"

      fake.decline_with = "issuer_declined"
      run_job(t("2026-12-18 09:00"))
      assert_equal %w[confirmed cancelled confirmed confirmed], weeks.map { place_of(_1, :marcus).status }
      lost = GroupClasses::Page.new(weeks.second.reload, users(:marcus), now: t("2026-12-18 09:00"))
      assert_equal [ "No place on Wed 23 Dec", "Join the class", true ], [ lost.title, lost.join_button, lost.myself_ticked? ], "one press gives it back"
      Children.add(users(:marcus), name: "Max", birth_year: 2018, now: t("2026-12-18 09:00"))
      parent = GroupClasses::Page.new(weeks.second, User.find(users(:marcus).id), now: t("2026-12-18 09:00"))
      assert_not parent.myself_ticked?, "with children nobody starts ticked"
      # Also when the card wasn't what stopped it: the student never cancelled.
      GroupClassPlace::LOST.each do |reason|
        place_of(weeks.second, :marcus).update!(cancelled_reason: reason)
        page = GroupClasses::Page.new(weeks.second.reload, users(:marcus), now: t("2026-12-18 09:00"))
        assert_includes page.intro, "The payment for your place on Wed 23 Dec couldn't be held, so you don't have that place. You keep the other weeks.", reason
      end
      place_of(weeks.second, :marcus).update!(cancelled_reason: "card")
      run_job(t("2026-12-25 09:00"))
      assert series.members.confirmed.exists?(learner: learners(:marcus))
      run_job(t("2027-01-01 09:00"))
      assert_not series.members.confirmed.exists?(learner: learners(:marcus))
      assert_equal [ [ false, true ], [ false, true ], [ true, false ] ],
                   told(:marcus, "class_place_lost").order(:created_at).map { _1.data.values_at("weekly_ended", "keeps_other_weeks") }
      lines = told(:daniel, "class_place_lost").order(:created_at).map { Push::Words.for(_1).to_s }
      assert_includes lines.first, "is given up. Marcus keeps the other weeks."
      assert_includes lines.last, "is given up. It was the third time, so Marcus is out of the weekly class."
      assert_equal "confirmed", place_of(weeks.first, :marcus).status, "the week that was held and is over stays his"

      # Back with a new start: the three times before don't count against him.
      back = t("2027-01-02 09:00")
      week = travel_to(back) { GroupClasses::ExtendWeekly.new(series, now: back).call }.first
      join(week, :marcus, at: back)
      run_job(week.starts_at - 5.days)
      assert_equal "card", place_of(week, :marcus).cancelled_reason
      assert series.members.confirmed.exists?(learner: learners(:marcus))
    end
  end

  # Two places of his given up before, and then his card is declined for a third week.
  { "two weeks not approved in time" => [ "not_approved", false ],
    "two weeks nobody could approve while HiCoach was closed" => [ "approval_shut", false ],
    "two weeks the other parent paid for" => [ "card", true, { payer: :lisa } ],
    "two weeks of another weekly class" => [ "card", true, { starts_at: "2026-12-16T11:00:00+08:00" } ] }.each do |before, (reason, stays, other)|
    test "#{before}, then a declined card: #{stays ? 'they stay in' : 'out of'} the weekly class" do
      series = make_class(repeats: true).group_class_series
      give_card(users(:marcus))
      with_payments do |fake|
        join(series.group_classes.order(:starts_at).first, :marcus)
        lost_in = series
        if other&.key?(:starts_at)
          lost_in = make_class(repeats: true, **other).group_class_series
          join(lost_in.group_classes.order(:starts_at).first, :marcus)
        end
        lost_in.group_classes.order(:starts_at)[1..2].each do |week|
          place_of(week, :marcus).update!(status: "cancelled", cancelled_reason: reason, cancelled_at: now + 1.day,
                                          **(other&.key?(:payer) ? { payer: users(other[:payer]) } : {}))
        end
        fake.decline_with = "issuer_declined"
        run_job(t("2027-01-01 09:00"))

        assert_equal "card", place_of(series.group_classes.order(:starts_at).fourth, :marcus).cancelled_reason
        assert_equal stays, series.members.confirmed.exists?(learner: learners(:marcus))
      end
    end
  end

  test "leaving while it is free, and the coach cancelling, let the holds go and charge nobody" do
    left = make_class
    cancelled = make_class(starts_at: "2026-12-16T11:00:00+08:00")
    give_card(users(:marcus))
    with_payments do |fake|
      [ left, cancelled ].each { join(_1, :marcus) }
      GroupClasses::Leave.new(left, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: t("2026-12-15 07:00")).call
      GroupClasses::Cancel.new(coach, cancelled, scope: "this_class", reason: "other", now: t("2026-12-15 07:00")).call
      run_job(t("2026-12-16 07:05"))
      assert_empty fake.held
      run_job(t("2026-12-16 12:05"))
      assert_empty fake.captured
      assert_empty earned(left) + earned(cancelled)
    end
  end

  test "a hold the bank dropped and a card that then says no: the price is owed, and paid later" do
    group_class = make_class
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      lost = place_of(group_class, :marcus).card_payments.sole
      fake.intent_becomes(lost.intent_id, "CANCELLED")
      Payments::Sync.new(lost, now: t("2026-12-16 08:30")).call
      fake.decline_with = "issuer_declined"
      run_job(t("2026-12-16 09:00"))

      owed = place_of(group_class, :marcus).unpaid_charge
      assert_equal [ 6000, "issuer_declined", nil ], [ owed.amount_cents, owed.reason, owed.paid_at ]
      assert_equal 1, told(:marcus, "class_unpaid").count
      assert_equal [ place_of(group_class, :priya) ], earned(group_class).map(&:group_class_place)
      coach_reads = -> { GroupClasses::Details.call(group_class.reload, now: t("2026-12-16 10:00"))[:students].to_h { _1.values_at(:learner_name, :unpaid_line) } }
      assert_equal({ "Marcus Tan" => "Not paid yet", "Priya Lim" => nil }, coach_reads.call)
      owed.update!(covered_at: t("2026-12-16 10:00"))
      assert_nil coach_reads.call["Marcus Tan"], "HiCoach has paid the coach for it"
      owed.update!(covered_at: nil)
      later = make_class(starts_at: "2026-12-30T08:00:00+08:00")
      assert_equal "payment_owed", refusal { join(later, :marcus, at: t("2026-12-16 10:00")) }

      fake.decline_with = nil
      travel_to(t("2026-12-16 10:05")) { Payments::Unpaid.pay(users(:marcus), now: Time.current) }
      assert owed.reload.paid?
      assert_nil coach_reads.call["Marcus Tan"]
      assert_equal [ 5684, 5684 ], earned(group_class).map(&:amount_cents)
    end
  end

  test "a hold the bank dropped and no card left to try: the price is owed, and the other student is still charged" do
    group_class = make_class
    %i[marcus priya].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus priya].each { join(group_class, _1) }
      lost = place_of(group_class, :marcus).card_payments.sole
      fake.intent_becomes(lost.intent_id, "CANCELLED")
      Payments::Sync.new(lost, now: t("2026-12-16 08:30")).call
      users(:marcus).payment_cards.update_all(status: "removed")
      run_job(t("2026-12-16 09:00"))

      owed = place_of(group_class, :marcus).unpaid_charge
      assert_equal [ 6000, nil ], [ owed.amount_cents, owed.paid_at ]
      assert_equal [ place_of(group_class, :priya) ], earned(group_class).map(&:group_class_place)

      # Pay now with still no card takes nothing and leaves it owed.
      travel_to(t("2026-12-16 10:05")) { Payments::Unpaid.pay(users(:marcus), now: Time.current) }
      assert_not owed.reload.paid?
    end
  end

  test "a student's dispute of a class payment comes off the coach's wallet" do
    group_class = make_class
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      run_job(t("2026-12-16 09:00"))
      payment = place_of(group_class, :marcus).card_payments.sole
      fake.dispute_becomes("dst_9", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000)
      entry = Payments::Chargeback.new("dst_9", now: t("2026-12-18 10:00")).call.coach_earnings.sole
      assert_equal [ -6000, payment.group_class_place, nil ], [ entry.amount_cents, entry.group_class_place, entry.lesson ]
      assert_equal "Marcus Tan", told(:daniel, "lesson_charge_disputed").sole.data["student_name"]
    end
  end

  # HiCoach can't refund a class's payment yet; the rule is the lesson's for when it can.
  test "a class payment partly refunded, then disputed: the coach gives back no more than was charged" do
    group_class = make_class
    give_card(users(:marcus))
    with_payments do |fake|
      join(group_class, :marcus)
      run_job(t("2026-12-16 09:00"))
      payment = place_of(group_class, :marcus).card_payments.sole
      payment.card_refunds.create!(amount_cents: 2000, status: "done")
      fake.dispute_becomes("dst_9", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 6000)
      assert_equal 4000, Payments::Chargeback.new("dst_9", now: t("2026-12-18 10:00")).call.taken_cents
    end
  end

  test "a class's hold doesn't stop lessons getting theirs" do
    group_class = make_class
    %i[marcus sarah_koh].each { give_card(users(_1)) }
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    with_payments do
      join(group_class, :marcus)
      travel_to(now) { CardHoldsJob.perform_now }
      assert_equal "held", lesson.card_payments.sole.status
      assert_equal "held", place_of(group_class, :marcus).card_payments.sole.status
    end
  end

  test "a student who joined before payments were on, with no card, isn't held or charged" do
    group_class = make_class
    join(group_class, :marcus)
    with_payments do |fake|
      run_job(now)
      run_job(t("2026-12-15 12:00"))
      run_job(t("2026-12-16 09:00"))
      assert_equal "confirmed", place_of(group_class, :marcus).status
      assert_empty fake.captured
      assert_nil place_of(group_class, :marcus).unpaid_charge
    end
  end

  test "a place's payment is for a place or a lesson, never both or neither" do
    card = give_card(users(:marcus))
    payment = CardPayment.new(payer: users(:marcus), payment_card: card, status: "starting", amount_cents: 6000)
    assert_not payment.valid?
    payment.lesson = lessons(:marcus_today)
    assert payment.valid?
  end
end
