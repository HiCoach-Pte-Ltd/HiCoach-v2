require "test_helper"

# The waiting list of a full class (spec, "The waiting list", Joshua, 11 Dec 2026). The class is 1 hour
# on Wed 16 Dec at 8:00 am, for up to 3 and needing 2: S$60 each for two, S$50 each for three, so S$60
# is held for a place. Marcus, Priya and Sarah fill it. Free cancellation ends on Tue 15 Dec at 8:00 am.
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
    travel_to(at) { GroupClasses::JoinWaitingList.new(group_class, users(user), now: at, myself: true, way: way).call }
  end

  def switch(group_class, user, way, at:)
    travel_to(at) { GroupClasses::WaitingList.switch(group_class, users(user), own(user)&.id.to_s, way, now: at) }
  end

  def leave(group_class, user, at:, scope: "this_class")
    travel_to(at) do
      GroupClasses::Leave.new(group_class, users(user), learner_id: own(user).id, scope: scope, now: at).call
    end
  end

  def give(group_class, at:) = travel_to(at) { GiveClassPlacesJob.perform_now(group_class.id) }
  def own(user) = Learner.find_by!(user: users(user))
  def place_of(group_class, user) = group_class.places.find_by(learner: own(user))
  def in_class?(group_class, user) = place_of(group_class, user)&.status == "confirmed"
  def wait_of(user) = GroupClassWait.where(payer: users(user)).order(:created_at).last
  def told(user, kind) = Notification.where(user: users(user), kind: kind).order(:created_at)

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

  test "a place that opens goes to the first in line, with the card held and both told" do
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
      assert_equal [ users(:lisa).name, false, 6000 ], data.values_at("learner_name", "every_week", "amount_cents")
      joined = told(:daniel, "class_joined").last.data
      assert_equal [ [ users(:lisa).name ], true, 3 ], joined.values_at("learner_names", "waiting_list", "joined")
    end
  end

  test "while someone is in line a place that opens isn't there for anyone else" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: now + 1.hour)
      assert_equal "class_full", refusal { join(group_class, :alex, at: now + 1.hour) }
      assert_equal :full, GroupClasses::Page.new(group_class, users(:alex), now: now + 1.hour).state
    end
  end

  test "a place given late frees whoever cancelled late, and can be given up free for an hour" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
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

  test "places are given automatically until 3 hours before; after that everyone in line is told and whoever joins first has it" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      late = t("2026-12-16 05:01")
      leave(group_class, :marcus, at: late)
      give(group_class, at: late)
      assert_not in_class?(group_class, :lisa)
      assert_equal [ 1, 1 ], [ told(:lisa, "class_place_open").count, told(:nina, "class_place_open").count ]
      assert_equal "class_list_closed", refusal { queue_up(group_class, :alex, at: late) }
      page = GroupClasses::Page.new(group_class, users(:lisa), now: late)
      assert_equal [ "A place is open now. The first to join has it." ], page.my_wait_rows.map(&:line)
      assert_nil page.my_wait_rows.sole.switch, "the way can still be switched after joining automatically stopped"
      assert_equal :joined, join(group_class, :alex, at: late).status
    end
  end

  test "Tell me when there's a place: not put in the class, told once for each place given up, and someone joining automatically goes first" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      queue_up(group_class, :nina, at: now + 2.minutes)

      # Nina joins automatically, so she has the place though Lisa is ahead of her; Lisa hears nothing.
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :nina)
      assert_empty told(:lisa, "class_place_open")

      # Nobody joins automatically now: Lisa is told, nothing is held for her, and the place is open to join.
      leave(group_class, :priya, at: now + 2.hours)
      give(group_class, at: now + 2.hours)
      give(group_class, at: now + 2.hours + 10.minutes)
      assert_not in_class?(group_class, :lisa)
      assert_equal 1, told(:lisa, "class_place_open").count, "told twice about the same place"
      assert_equal [ "Beginners' clinic", [ users(:lisa).name ] ], told(:lisa, "class_place_open").sole.data.values_at("title", "learner_names")
      assert_equal 4, fake.held.size, "a card was held for someone who only asked to be told"
      assert GroupClasses::Page.new(group_class, users(:alex), now: now + 2.hours).can_join?

      # Another place given up tells her again.
      leave(group_class, :sarah_koh, at: now + 3.hours)
      give(group_class, at: now + 3.hours)
      assert_equal 2, told(:lisa, "class_place_open").count

      # She joins the class herself: she has the place, and her place in line is used.
      assert_equal :joined, join(group_class, :lisa, at: now + 3.hours).status
      assert_equal "given", wait_of(:lisa).status
    end
  end

  test "being told needs no card; joining automatically, and switching to it, do" do
    with_payments do
      group_class = full_class
      users(:lisa).payment_cards.update_all(status: "disabled")
      assert_equal "card_needed", refusal { queue_up(group_class, :lisa, at: now + 1.minute) }
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      assert_equal "card_needed", refusal { switch(group_class, :lisa, "automatic", at: now + 2.minutes) }
      assert_equal "tell", wait_of(:lisa).way
      assert_equal "class_wait_way", refusal { queue_up(group_class, :nina, at: now + 2.minutes, way: nil) }
    end
  end

  test "switching keeps the place in line" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    queue_up(group_class, :nina, at: now + 2.minutes)
    assert switch(group_class, :lisa, "tell", at: now + 3.minutes)
    assert switch(group_class, :lisa, "automatic", at: now + 4.minutes)
    assert_equal [ users(:lisa).id, users(:nina).id ], GroupClasses::WaitingList.line(group_class).map(&:payer_id)
    assert_not switch(group_class, :alex, "tell", at: now + 4.minutes), "someone not in line switched"
  end

  test "a weekly class's list joins automatically only" do
    weekly = full_weekly
    queue_up(weekly, :alex, at: now + 5.minutes, way: "tell")
    assert_equal "automatic", wait_of(:alex).way
    assert_equal "class_wait_way", refusal { switch(weekly, :alex, "tell", at: now + 6.minutes) }
    assert_empty GroupClasses::Page.new(weekly, users(:alex), now: now + 6.minutes).ways
  end

  test "someone whose account is switched off isn't told" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
    users(:lisa).update_columns(switched_off_at: now + 2.minutes)
    leave(group_class, :marcus, at: now + 1.hour)
    give(group_class, at: now + 1.hour)
    assert_empty told(:lisa, "class_place_open")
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

  test "a declined card gives up the place, which is then there for anyone" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: now + 1.hour)
      fake.decline_with = "issuer_declined"
      give(group_class, at: now + 1.hour)
      assert_equal "cancelled", place_of(group_class, :lisa).status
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

  test "someone away that day is passed over and stays in line" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes)
      StudentHoliday.create!(learner: own(:lisa), starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), set_by: users(:lisa))
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert in_class?(group_class, :nina)
      assert_equal "waiting", wait_of(:lisa).status
    end
  end

  test "a weekly class gives one week when one opens, and every week when someone leaves" do
    with_payments do
      first = full_weekly
      series = first.group_class_series
      queue_up(first, :lisa, at: now + 1.minute)

      leave(first, :priya, at: now + 1.hour)
      give(first, at: now + 1.hour)
      assert_equal [ first ], GroupClassPlace.confirmed.where(learner: own(:lisa)).map(&:group_class)
      assert_equal "waiting", wait_of(:lisa).status
      note = told(:lisa, "class_place_given").sole
      message = Emails::Urgent.message(note)
      assert_equal "You're in the class on Wed 16 Dec", message.subject
      assert_equal "A place opened, so you're in Beginners' clinic with Daniel on Wed 16 Dec, 8:00 am.", message.lines.first
      assert_equal "https://hicoach.app/g/#{first.shared_code}?week=2026-12-16", message.url
      assert_equal "class_full", refusal { join(first, :priya, at: now + 1.hour) }

      # She gives that week up again: it isn't handed straight back to her, and Priya can have it.
      leave(first, :lisa, at: now + 2.hours)
      give(first, at: now + 2.hours)
      assert_not in_class?(first, :lisa)
      assert_equal :joined, join(first, :priya, at: now + 2.hours).status

      leave(first, :marcus, at: now + 3.hours, scope: "every_week")
      give(first, at: now + 3.hours)
      assert series.members.confirmed.exists?(learner: own(:lisa))
      assert_equal [ "23 Dec", "30 Dec", "6 Jan" ],
                   GroupClassPlace.confirmed.where(learner: own(:lisa)).map { _1.group_class.starts_at.in_time_zone }.sort.map { _1.strftime("%-d %b") }
      assert_equal "given", wait_of(:lisa).status
      assert_equal 2, GroupClassPlace.confirmed.where(group_class: series.group_classes.order(:starts_at).second).count
    end
  end

  test "a weekly class with one week's gap can't be joined for every week" do
    first = full_weekly
    leave(first, :priya, at: now + 1.hour)
    assert_equal "class_full", refusal { join(first, :alex, at: now + 1.hour) }
    page = GroupClasses::Page.new(first, users(:alex), now: now + 1.hour)
    assert_equal [ :full, "There is no place every week just now. Nobody is on the waiting list yet." ], [ page.state, page.intro ]

    # On the list, Alex gets the open week at once.
    queue_up(first, :alex, at: now + 1.hour)
    give(first, at: now + 1.hour)
    assert in_class?(first, :alex)
    assert_equal 2, first.joined
  end

  test "the coach cancelling the class ends its list, and those in line are told" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    details = GroupClasses::Details.call(group_class, now: now + 1.hour)
    assert_equal [ { learner_name: users(:lisa).name, learner_age: nil, payer_name: nil, pays_monthly: false } ], details[:waiting_list]
    assert_equal "When a place opens, the first in line who joins automatically gets it, until 3 hours before the class. " \
                 "The others are told, and the first to join has it.", details[:waiting_line]
    assert_equal "Its 3 students are told, and nobody is charged. The one on the waiting list is told too.", details[:cancel_line]

    GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: "other", now: now + 1.hour).call
    assert_equal "closed", wait_of(:lisa).status
    assert_equal 1, told(:lisa, "class_wait_ended").count
  end

  test "nobody is in line twice, or when they are in the class already" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    assert_equal "class_in_line", refusal { queue_up(group_class, :lisa, at: now + 2.minutes) }
    assert_equal "class_in_line", refusal { queue_up(group_class, :marcus, at: now + 2.minutes) }
  end
end
