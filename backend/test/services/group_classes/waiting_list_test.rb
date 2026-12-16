require "test_helper"

# The waiting list of a full class and its two choices (spec, "The waiting list: two choices", Joshua,
# 11 Dec 2026). The class is 1 hour on Wed 16 Dec at 8:00 am, for up to 3 and needing 2: S$60 each for
# two, S$50 each for three, so S$60 is held for a place. Marcus, Priya and Sarah fill it. Free
# cancellation ends on Tue 15 Dec at 8:00 am, and joining automatically stops on Wed 16 Dec at 5:00 am.
class GroupClasses::WaitingListTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    %i[marcus priya sarah_koh lisa nina alex].each { give_card(users(_1)) }
  end

  def make_class(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 3, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ] }.merge(overrides)
    travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def full_class = make_class.tap { |group_class| %i[marcus priya sarah_koh].each { join(group_class, _1) } }

  # A weekly class for two, on Wednesdays from 16 Dec, with Marcus and Priya in it.
  def full_weekly
    make_class(repeats: true, capacity: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ])
      .tap { |group_class| %i[marcus priya].each { join(group_class, _1) } }
  end

  def join(group_class, user, at: now)
    travel_to(at) { GroupClasses::Join.new(group_class, users(user), now: at, myself: true).call }
  end

  def queue_up(group_class, user, at:, way: "automatic")
    travel_to(at) { GroupClasses::JoinWaitingList.new(group_class, users(user), now: at, way: way, myself: true).call }
  end

  def leave(group_class, user, at:, scope: "this_class")
    travel_to(at) do
      GroupClasses::Leave.new(group_class, users(user), learner_id: own(user).id, scope: scope, now: at).call
    end
  end

  def give(group_class, at:) = travel_to(at) { GiveClassPlacesJob.perform_now(group_class.id) }

  # Someone in line takes the place they were told of.
  def take(group_class, user, at:)
    travel_to(at) { GroupClasses::GivePlaces.new(group_class, now: at).take(users(user), own(user).id) }
  end

  def switch(group_class, user, way, at:)
    travel_to(at) { GroupClasses::WaitingList.switch(group_class, users(user), own(user).id, way, now: at) }
  end

  def own(user) = Learner.find_by!(user: users(user))
  def place_of(group_class, user) = group_class.places.find_by(learner: own(user))
  def in_class?(group_class, user) = place_of(group_class, user)&.status == "confirmed"
  def wait_of(user) = GroupClassWait.where(payer: users(user)).order(:created_at).last
  def told(user, kind) = Notification.where(user: users(user), kind: kind).order(:created_at)

  # Only this account's card is declined.
  def decline(fake, user)
    customer = users(user).airwallex_customer_id
    fake.define_singleton_method(:confirm_hold) do |intent_id, customer_id:, consent_id:|
      next Payments::Hold.new(status: "declined", failure_code: "do_not_honor") if customer_id == customer

      super(intent_id, customer_id: customer_id, consent_id: consent_id)
    end
  end

  def refusal
    yield
    nil
  rescue Requests::Refused => e
    e.code
  end

  test "nobody joins the waiting list of a class whose coach's account is switched off" do
    group_class = full_class
    users(:daniel).update_columns(switched_off_at: now)

    assert_equal "coach_off", refusal { queue_up(group_class, :lisa, at: now) }
    assert_not GroupClassWait.exists?(payer: users(:lisa))
  end

  test "joining the list means picking one of the two ways, and only joining automatically needs a card" do
    with_payments do
      group_class = full_class
      assert_equal "class_way", refusal { queue_up(group_class, :lisa, at: now, way: "soon") }

      users(:lisa).payment_cards.update_all(status: "disabled")
      assert_equal "card_needed", refusal { queue_up(group_class, :lisa, at: now) }
      queue_up(group_class, :lisa, at: now, way: "tell_me")
      assert_equal %w[waiting tell_me], [ wait_of(:lisa).status, wait_of(:lisa).way ]
    end
  end

  test "a place that opens goes to the first in line who joins automatically, with the card held and both told" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)
      assert_equal 3, fake.held.size, "nothing is held while they wait"

      at = now + 1.hour
      assert_enqueued_with(job: GiveClassPlacesJob, args: [ group_class.id ]) { leave(group_class, :marcus, at: at) }
      give(group_class, at: at)

      assert in_class?(group_class, :lisa)
      assert_not in_class?(group_class, :nina)
      assert_equal [ 4, 6000 ], [ fake.held.size, fake.held.last.last ]
      assert_equal %w[given waiting], [ wait_of(:lisa).status, wait_of(:nina).status ]
      data = told(:lisa, "class_place_given").sole.data
      assert_equal [ users(:lisa).name, 6000 ], data.values_at("learner_name", "amount_cents")
      joined = told(:daniel, "class_joined").last.data
      assert_equal [ [ users(:lisa).name ], true, 3 ], joined.values_at("learner_names", "waiting_list", "joined")
      assert_empty told(:nina, "class_place_open"), "the class is full again, so nobody is told of a place"
    end
  end

  test "someone who joins automatically goes before someone who asked to be told, whoever was in line first" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")
      queue_up(group_class, :nina, at: now + 2.minutes)

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)

      assert in_class?(group_class, :nina)
      assert_not in_class?(group_class, :lisa)
      assert_equal "waiting", wait_of(:lisa).status
      assert_empty told(:lisa, "class_place_open")
      assert_equal 4, fake.held.size
    end
  end

  test "someone who asked to be told is told once, isn't in the class until they take the place, and pays as for any place" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")

      late = t("2026-12-15 12:00")
      leave(group_class, :marcus, at: late)
      give(group_class, at: late)
      give(group_class, at: late + 10.minutes)

      assert_not in_class?(group_class, :lisa)
      assert_equal 3, fake.held.size, "nothing is held until the place is taken"
      note = told(:lisa, "class_place_open").sole
      assert_equal [ [ users(:lisa).name ], group_class.id ], note.data.values_at("learner_names", "group_class_id")
      message = Emails::Urgent.message(note)
      assert_equal "A place has opened in the class on Wed 16 Dec", message.subject
      assert_equal [ "A place has opened in Beginners' clinic with Daniel on Wed 16 Dec, 8:00 am.",
                     "The first to take it gets it, so it may be gone when you look. Take it on the class's page." ], message.lines
      assert_equal "https://hicoach.app/g/#{group_class.shared_code}", message.url
      page = GroupClasses::Page.new(group_class.reload, users(:lisa), now: late + 10.minutes)
      assert_equal [ "There's a place for you now. The first to take it gets it.", "Take the place" ], page.my_wait_rows.sole.to_h.values_at(:line, :take)

      take(group_class, :lisa, at: late + 20.minutes)

      assert in_class?(group_class, :lisa)
      assert_equal [ 4, 6000 ], [ fake.held.size, fake.held.last.last ]
      assert_equal "given", wait_of(:lisa).status
      # Their own choice, so no free hour: the place costs what it costs anyone who cancels this late.
      assert_nil place_of(group_class, :lisa).free_until
      assert_equal 5000, GroupClasses::LateCancel.cost_cents(place_of(group_class, :lisa), now: late + 21.minutes)
      assert_nil place_of(group_class, :marcus).reload.late_charge_cents, "Marcus's place was taken, so he pays nothing"
      assert_empty told(:lisa, "class_place_given")
      assert_equal [ [ users(:lisa).name ], true ], told(:daniel, "class_joined").last.data.values_at("learner_names", "waiting_list")
    end
  end

  test "everyone who asked to be told is told at once; the first to take the place has it and the other is told it's gone" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell_me")

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_equal [ 1, 1 ], [ told(:lisa, "class_place_open").count, told(:nina, "class_place_open").count ]

      take(group_class, :nina, at: now + 2.hours)
      error = assert_raises(Requests::Refused) { take(group_class, :lisa, at: now + 2.hours + 1.minute) }

      assert_equal [ "class_place_gone", "Someone else took the place first. You're still on the waiting list." ], [ error.code, error.message ]
      assert in_class?(group_class, :nina)
      assert_not in_class?(group_class, :lisa)
      assert_equal "waiting", wait_of(:lisa).status
      assert_equal 4, fake.held.size, "only the one who has the place is held"
      assert_empty CardPayment.where(payer: users(:lisa))

      # The class was full in between, so the next place to open is said again.
      leave(group_class, :priya, at: now + 3.hours)
      give(group_class, at: now + 3.hours)
      assert_equal 2, told(:lisa, "class_place_open").count
    end
  end

  test "a place only people who asked to be told wait for is there for anyone, and whoever is first has it" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)

      assert_equal :open, GroupClasses::Page.new(group_class.reload, users(:alex), now: now + 1.hour).state
      assert_equal :joined, join(group_class, :alex, at: now + 1.hour).status
      assert_equal "class_place_gone", refusal { take(group_class, :lisa, at: now + 2.hours) }
    end
  end

  test "someone taking a place whose card is declined stays in line and can try again" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)

      fake.decline_with = "issuer_declined"
      assert_equal "card_declined", refusal { take(group_class, :lisa, at: now + 2.hours) }
      assert_equal [ false, "waiting" ], [ in_class?(group_class, :lisa), wait_of(:lisa).status ]
      assert_equal 2, group_class.reload.joined
      assert_empty told(:lisa, "class_place_missed")

      fake.decline_with = nil
      take(group_class, :lisa, at: now + 3.hours)
      assert in_class?(group_class, :lisa)
    end
  end

  test "nobody takes a place they aren't in line for, or one that isn't open" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")
      assert_equal "class_place_gone", refusal { take(group_class, :lisa, at: now + 1.hour) }
      assert_equal "class_not_in_line", refusal { take(group_class, :alex, at: now + 1.hour) }
    end
  end

  test "a place given late frees whoever cancelled late, and can be given up free for an hour" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      # Exactly 3 hours before the class: still given automatically.
      five = t("2026-12-16 05:00")
      leave(group_class, :marcus, at: five)
      assert_equal 5000, place_of(group_class, :marcus).late_charge_cents
      give(group_class, at: five)

      assert in_class?(group_class, :lisa)
      assert_nil place_of(group_class, :marcus).late_charge_cents
      assert_equal 1, told(:marcus, "class_place_taken").count
      mine = place_of(group_class, :lisa)
      assert_nil GroupClasses::LateCancel.cost_cents(mine, now: t("2026-12-16 06:00"))
      assert_equal 5000, GroupClasses::LateCancel.cost_cents(mine, now: t("2026-12-16 06:01"))
      page = GroupClasses::Page.new(group_class.reload, users(:lisa), now: t("2026-12-16 05:30"))
      assert_equal [ "Your place came from the waiting list, so you can cancel it for free until Wed 16 Dec, 6:00 am." ], page.given_lines
    end
  end

  test "joining automatically stops 3 hours before the class: after that everyone in line is told, and nobody is charged unasked" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell_me")

      late = t("2026-12-16 05:01")
      leave(group_class, :marcus, at: late)
      give(group_class, at: late)

      assert_not in_class?(group_class, :lisa)
      assert_equal 3, fake.held.size
      assert_equal [ 1, 1 ], [ told(:lisa, "class_place_open").count, told(:nina, "class_place_open").count ]
      assert_empty told(:lisa, "class_place_given")
      page = GroupClasses::Page.new(group_class.reload, users(:lisa), now: late)
      assert_equal [ "Take the place", nil ], page.my_wait_rows.sole.to_h.values_at(:take, :switch_way)

      # The list can still be joined, to be told; the first to take the place has it.
      queue_up(group_class, :alex, at: late, way: "tell_me")
      assert_equal [ "tell_me" ], GroupClasses::Page.new(group_class, users(:sarah_koh), now: late).wait_ways.map(&:way)
      take(group_class, :nina, at: late + 1.minute)
      assert in_class?(group_class, :nina)
      assert_equal "class_place_gone", refusal { take(group_class, :lisa, at: late + 2.minutes) }
    end
  end

  test "someone with no card is passed over, told, and off the list" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)
      users(:lisa).payment_cards.update_all(status: "disabled")
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :nina)
      assert_equal "missed", wait_of(:lisa).status
      note = told(:lisa, "class_place_missed").sole
      assert_equal "no_card", note.data["reason"]
      message = Emails::Urgent.message(note)
      assert_equal "Your place in the class on Wed 16 Dec went to the next in line", message.subject
      assert_includes message.lines.first, "There's no card on your account that can be charged, so it went to the next in line."
    end
  end

  # Joshua, 12 Dec 2026: no card of a switched-off account is held. One still in line (it got past the
  # switching off) mustn't keep the place from everyone behind them.
  test "someone whose account is switched off is passed over with nothing held or said, and the next in line has the place" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)
      users(:lisa).update_columns(switched_off_at: now + 3.minutes)

      at = now + 1.hour
      leave(group_class, :marcus, at: at)
      give(group_class, at: at)

      assert in_class?(group_class, :nina)
      assert_not in_class?(group_class, :lisa)
      assert_equal [ "left", "given" ], [ wait_of(:lisa).status, wait_of(:nina).status ]
      assert_empty Notification.where(user: users(:lisa))
      assert_empty CardPayment.where(payer: users(:lisa))
      assert_equal [ users(:nina) ], CardPayment.where(status: "held", created_at: at..).map(&:payer)
    end
  end

  test "a card that fails is skipped and told, and the place goes to the next in line" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)
      decline(fake, :lisa)

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)

      assert_equal "cancelled", place_of(group_class, :lisa).status
      assert_equal "missed", wait_of(:lisa).status
      assert_equal "declined", told(:lisa, "class_place_missed").sole.data["reason"]
      assert in_class?(group_class, :nina)
      assert_equal [ users(:nina) ], CardPayment.where(status: "held", created_at: (now + 1.hour)..).map(&:payer)
    end
  end

  test "a declined card with nobody else in line leaves the place there for anyone" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: now + 1.hour)
      fake.decline_with = "issuer_declined"
      give(group_class, at: now + 1.hour)
      assert_equal "declined", told(:lisa, "class_place_missed").sole.data["reason"]
      fake.decline_with = nil
      assert_equal :joined, join(group_class, :alex, at: now + 2.hours).status
    end
  end

  test "a bank that wants to approve: the place is theirs until the deadline, and past it goes to the next" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)
      fake.needs_action = true
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :lisa)
      travel_to(now + 1.hour) { ClassPaymentsJob.perform_now }
      assert_equal 1, told(:lisa, "class_needs_approval").count

      noon = t("2026-12-15 12:00")
      leave(group_class, :priya, at: noon)
      give(group_class, at: noon)
      assert_not in_class?(group_class, :nina)
      assert_equal "approval", told(:nina, "class_place_missed").sole.data["reason"]
      assert_equal "released", place_of(group_class, :nina).card_payments.sole.status
    end
  end

  test "when Airwallex can't be reached they stay in line, and the next run gives the place" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: now + 1.hour)
      fake.down = true
      give(group_class, at: now + 1.hour)
      assert_equal [ false, "waiting" ], [ in_class?(group_class, :lisa), wait_of(:lisa).status ]
      fake.down = false
      travel_to(now + 70.minutes) { GiveClassPlacesJob.perform_now }
      assert in_class?(group_class, :lisa)
    end
  end

  test "someone away that day is passed over and stays in line, and isn't told of a place either" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :alex, at: now + 2.minutes, way: "tell_me")
      queue_up(group_class, :nina, at: now + 3.minutes)
      %i[lisa alex].each do |user|
        StudentHoliday.create!(learner: own(user), starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), set_by: users(user))
      end
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :nina)
      assert_equal "waiting", wait_of(:lisa).status

      leave(group_class, :priya, at: now + 2.hours)
      give(group_class, at: now + 2.hours)
      assert_empty told(:alex, "class_place_open")
    end
  end

  test "changing how you wait keeps your place in line, and joining automatically needs a card" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell_me")
      queue_up(group_class, :nina, at: now + 2.minutes)

      users(:lisa).payment_cards.update_all(status: "disabled")
      assert_equal "card_needed", refusal { switch(group_class, :lisa, "automatic", at: now + 10.minutes) }
      assert_equal "tell_me", wait_of(:lisa).way
      users(:lisa).payment_cards.update_all(status: "active")

      # Sent twice, the second changes nothing.
      2.times { switch(group_class, :lisa, "automatic", at: now + 10.minutes) }
      assert_equal "automatic", wait_of(:lisa).way
      assert_equal "You now join automatically.", GroupClasses::WaitingList.way_notice(wait_of(:lisa), users(:lisa))
      assert_equal "class_way", refusal { switch(group_class, :lisa, "soon", at: now + 10.minutes) }
      assert_equal "class_not_in_line", refusal { switch(group_class, :alex, "tell_me", at: now + 10.minutes) }

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :lisa), "Lisa was in line before Nina, and still is"
      assert_not in_class?(group_class, :nina)

      # Nina would rather be told: the next place isn't hers until she takes it.
      switch(group_class, :nina, "tell_me", at: now + 2.hours)
      leave(group_class, :priya, at: now + 3.hours)
      give(group_class, at: now + 3.hours)
      assert_not in_class?(group_class, :nina)
      assert_equal 1, told(:nina, "class_place_open").count
    end
  end

  test "someone who leaves the list gets nothing, and the place goes to the next in line" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)

      assert GroupClasses::WaitingList.leave(group_class, users(:lisa), own(:lisa).id, now: now + 10.minutes)
      assert_not GroupClasses::WaitingList.leave(group_class, users(:lisa), own(:lisa).id, now: now + 11.minutes)
      assert GroupClasses::WaitingList.left?(group_class, users(:lisa), own(:lisa).id)

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :nina)
      assert_not in_class?(group_class, :lisa)
      assert_empty Notification.where(user: users(:lisa))
    end
  end

  test "a weekly class has a list for each week: a place in line is for that week's class only" do
    with_payments do
      first = full_weekly
      series = first.group_class_series
      second = series.group_classes.order(:starts_at).second
      queue_up(first, :lisa, at: now + 1.minute)
      queue_up(second, :nina, at: now + 2.minutes, way: "tell_me")
      assert_equal [ [ first.id, nil ], [ second.id, nil ] ],
                   [ wait_of(:lisa), wait_of(:nina) ].map { [ _1.group_class_id, _1.group_class_series_id ] }

      # A place opens in the first week: Lisa has it for that week, and week two's list hears nothing.
      leave(first, :priya, at: now + 1.hour)
      give(first, at: now + 1.hour)
      give(second, at: now + 1.hour)
      assert_equal [ first ], GroupClassPlace.confirmed.where(learner: own(:lisa)).map(&:group_class)
      assert_equal "given", wait_of(:lisa).status
      assert_empty told(:nina, "class_place_open")
      note = told(:lisa, "class_place_given").sole
      message = Emails::Urgent.message(note)
      assert_equal "You're in the class on Wed 16 Dec", message.subject
      assert_equal "A place opened, so you're in Beginners' clinic with Daniel on Wed 16 Dec, 8:00 am.", message.lines.first
      assert_equal "https://hicoach.app/g/#{first.shared_code}?week=2026-12-16", message.url
      assert_equal "class_full", refusal { join(first, :priya, at: now + 1.hour) }

      # A place opens in week two: Nina is told of that week, and takes it for that week only.
      leave(second, :priya, at: now + 2.hours)
      give(second, at: now + 2.hours)
      assert_equal second.id, told(:nina, "class_place_open").sole.data["group_class_id"]
      take(second, :nina, at: now + 3.hours)
      assert_equal [ second ], GroupClassPlace.confirmed.where(learner: own(:nina)).map(&:group_class)

      # Marcus leaves for good. Nobody on a week's list gets his place every week: it is there to join.
      leave(first, :marcus, at: now + 4.hours, scope: "every_week")
      series.group_classes.each { give(_1, at: now + 4.hours) }
      assert_not series.members.confirmed.exists?(learner: [ own(:lisa), own(:nina) ])
      assert_equal :joined, join(first, :alex, at: now + 4.hours).status
      assert series.members.confirmed.exists?(learner: own(:alex))
    end
  end

  test "a weekly class with one week's gap can't be joined for every week" do
    first = full_weekly
    leave(first, :priya, at: now + 1.hour)
    assert_equal "class_full", refusal { join(first, :alex, at: now + 1.hour) }
    page = GroupClasses::Page.new(first, users(:alex), now: now + 1.hour)
    assert_equal [ :full, "There is no place every week just now. Nobody is on the waiting list yet." ], [ page.state, page.intro ]
    assert_equal "This list is for the class on Wed 16 Dec only. Each week has a list of its own.", page.wait_lines.first

    # On the list, Alex gets the open week at once.
    queue_up(first, :alex, at: now + 1.hour)
    give(first, at: now + 1.hour)
    assert in_class?(first, :alex)
    assert_equal 2, first.joined
  end

  test "the coach sees how each person waits; cancelling the class ends its list, and those in line are told" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    queue_up(group_class, :nina, at: now + 2.minutes, way: "tell_me")
    details = GroupClasses::Details.call(group_class, now: now + 1.hour)
    assert_equal [ [ users(:lisa).name, "automatic", "Joins automatically" ], [ users(:nina).name, "tell_me", "Told when there's a place" ] ],
                 details[:waiting_list].map { _1.values_at(:learner_name, :way, :way_line) }
    assert_equal "When a place opens, the first in line who joins automatically gets it, until 3 hours before the class. " \
                 "Otherwise everyone on the list is told, and the first to take it gets it.", details[:waiting_line]
    assert_equal "Its 3 students are told, and nobody is charged. The 2 on the waiting list are told too.", details[:cancel_line]

    GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: "other", now: now + 1.hour).call
    assert_equal %w[closed closed], [ wait_of(:lisa).status, wait_of(:nina).status ]
    assert_equal [ 1, 1 ], [ told(:lisa, "class_wait_ended").count, told(:nina, "class_wait_ended").count ]
  end

  test "a cancelled week of a weekly class ends that week's list, and the other weeks' lists go on" do
    first = full_weekly
    second = first.group_class_series.group_classes.order(:starts_at).second
    queue_up(first, :lisa, at: now + 1.minute)
    queue_up(second, :nina, at: now + 2.minutes)

    GroupClasses::Cancel.new(coach, first, scope: "this_class", reason: "other", now: now + 1.hour).call

    assert_equal %w[closed waiting], [ wait_of(:lisa).status, wait_of(:nina).status ]
    assert_equal [ 1, 0 ], [ told(:lisa, "class_wait_ended").count, told(:nina, "class_wait_ended").count ]
  end

  test "nobody is in line twice, or when they are in the class already" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    assert_equal "class_in_line", refusal { queue_up(group_class, :lisa, at: now + 2.minutes, way: "tell_me") }
    assert_equal "class_in_line", refusal { queue_up(group_class, :marcus, at: now + 2.minutes) }
    assert_equal "automatic", wait_of(:lisa).way
  end
end
