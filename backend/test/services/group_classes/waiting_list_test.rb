require "test_helper"

# The waiting list of a full class and its two choices (spec, "The waiting list: two choices", Joshua,
# 11 Dec 2026): "Join automatically" (way "automatic") and "Tell me when there's a place" (way "tell").
# The class is 1 hour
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
    travel_to(at) { GroupClasses::JoinWaitingList.new(group_class, users(user), way: way, now: at, myself: true).call }
  end

  def change_way(group_class, user, way, at:)
    travel_to(at) do
      GroupClasses::WaitingList.change_way(group_class, users(user), own(user).id, way: way, now: at)
      GroupClasses::GivePlaces.new(group_class, now: at).call
    end
  end

  def wait_line(group_class, user, at:) = GroupClasses::Page.new(group_class.reload, users(user), now: at).my_wait_rows.sole.line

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

  # Lisa gets the place of Marcus at 5:00 am, 3 hours before the class.
  def given_at_five
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    five = t("2026-12-16 05:00")
    leave(group_class, :marcus, at: five)
    give(group_class, at: five)
    group_class
  end

  def cost(group_class, at) = GroupClasses::LateCancel.cost_cents(place_of(group_class, :lisa), now: t("2026-12-16 #{at}"))
  def given_line(group_class, at) = GroupClasses::Page.new(group_class.reload, users(:lisa), now: t("2026-12-16 #{at}")).given_lines.sole
  def email(at) = travel_to(t("2026-12-16 #{at}")) { ReminderMailer.urgent(told(:lisa, "class_place_given").sole).deliver_now.text_part.body.to_s }

  test "the hour to give a place up free starts when the email about it goes out, however late that is, and the first counts" do
    with_payments do
      group_class = given_at_five
      assert_nil cost(group_class, "06:30"), "she hasn't been told yet"
      assert_equal "Your place came from the waiting list, so you can cancel it for free for an hour after our message about it reaches you.",
                   given_line(group_class, "06:30")

      assert_includes email("06:40"), "That's free until Wed 16 Dec, 7:40 am."
      assert_equal "Your place came from the waiting list, so you can cancel it for free until Wed 16 Dec, 7:40 am.", given_line(group_class, "06:45")
      assert_includes email("07:00"), "That's free until Wed 16 Dec, 7:40 am.", "a second email starts no second hour"
      assert_equal [ nil, 5000 ], [ cost(group_class, "07:40"), cost(group_class, "07:41") ]
      assert_includes email("07:45"), "It's too late to cancel the class on Wed 16 Dec for free, so you still pay for that one."
    end
  end

  test "a push that reaches a phone starts the hour; one that Firebase didn't take doesn't" do
    with_payments do
      phone = give_phone(users(:lisa), exp: t("2027-01-10 08:00"))
      group_class = given_at_five
      notice = told(:lisa, "class_place_given").sole
      with_push do |firebase|
        firebase.answer(Push::Result.failed("INVALID_ARGUMENT"))
        travel_to(t("2026-12-16 05:10")) { Push.deliver(notice, phone, now: Time.current) }
        assert_nil cost(group_class, "06:11"), "nothing has reached her yet"
        travel_to(t("2026-12-16 05:20")) { Push.deliver(notice, phone, now: Time.current) }
      end
      assert_equal [ nil, 5000 ], [ cost(group_class, "06:20"), cost(group_class, "06:21") ]
    end
  end

  test "opening the notice in the app starts the hour, and so does opening the class's page" do
    with_payments do
      group_class = given_at_five
      NoticeList.read(users(:lisa), told(:lisa, "class_place_given").sole.id, now: t("2026-12-16 05:10"))
      assert_equal [ nil, 5000 ], [ cost(group_class, "06:10"), cost(group_class, "06:11") ]

      place_of(group_class, :lisa).update!(free_from_notice: true)
      GroupClasses::GivePlaces.page_opened(group_class, users(:marcus), now: t("2026-12-16 05:30"))
      assert_nil cost(group_class, "06:31"), "someone else opened it"
      GroupClasses::GivePlaces.page_opened(group_class, users(:lisa), now: t("2026-12-16 05:40"))
      GroupClasses::GivePlaces.page_opened(group_class, users(:lisa), now: t("2026-12-16 06:20"))
      assert_equal [ nil, 5000 ], [ cost(group_class, "06:40"), cost(group_class, "06:41") ], "opening it again starts no second hour"
    end
  end

  test "the free time ends when nothing can reach her any more: the hour then counts from when the place opened" do
    with_payments do
      group_class = given_at_five
      assert_nil cost(group_class, "07:30")
      users(:lisa).update!(reminder_emails_stopped_at: t("2026-12-16 07:35"))
      assert_equal 5000, cost(group_class, "07:59")
      assert_empty GroupClasses::Page.new(group_class.reload, users(:lisa), now: t("2026-12-16 07:59")).given_lines
    end
  end

  test "someone who can be reached by neither phone nor email has the hour from when the place opened" do
    users(:lisa).update!(reminder_emails_stopped_at: now)
    with_payments do
      group_class = given_at_five
      assert_equal [ nil, 5000 ], [ cost(group_class, "06:00"), cost(group_class, "06:01") ]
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
      GroupClasses::GivePlaces.notice_reached(told(:lisa, "class_place_given").sole, now: five)
      mine.reload
      assert_nil GroupClasses::LateCancel.cost_cents(mine, now: t("2026-12-16 06:00"))
      assert_equal 5000, GroupClasses::LateCancel.cost_cents(mine, now: t("2026-12-16 06:01"))
      page = GroupClasses::Page.new(group_class.reload, users(:lisa), now: t("2026-12-16 05:30"))
      assert_equal [ "Your place came from the waiting list, so you can cancel it for free until Wed 16 Dec, 6:00 am." ], page.given_lines
      assert_nil page.cancel_line
    end
  end

  test "in line and owing for a lesson: no change to joining automatically, and no place for who had picked that" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      %i[lisa nina].zip(%i[chloe_dec_19 marcus_today]).each do |user, lesson|
        UnpaidCharge.create!(lesson: lessons(lesson), payer: users(user), amount_cents: 8000, reason: "issuer_declined")
      end
      assert_equal "payment_owed", refusal { change_way(group_class, :nina, "automatic", at: now + 3.minutes) }

      held = fake.held.size
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_equal [ false, "missed", held ], [ in_class?(group_class, :lisa), wait_of(:lisa).status, fake.held.size ]
      assert_equal "owed", told(:lisa, "class_place_missed").sole.data["reason"]
    end
  end

  test "automatic joining stops 3 hours before: after that everyone in line is told, nothing is held, and whoever joins first has it" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      late = t("2026-12-16 05:01")
      assert_equal "Automatic joining has stopped. We'll tell you when there's a place.", wait_line(group_class, :lisa, at: late)
      leave(group_class, :marcus, at: late)
      give(group_class, at: late)

      assert_not in_class?(group_class, :lisa)
      assert_equal 3, fake.held.size, "a card was held after automatic joining stopped"
      assert_equal [ 1, 1 ], [ told(:lisa, "class_place_open").count, told(:nina, "class_place_open").count ]
      assert_empty told(:lisa, "class_place_given")
      assert_equal "Automatic joining has stopped. There's a place now. Join the class to take it.", wait_line(group_class, :lisa, at: late)
      assert_equal "There's a place now. Join the class to take it.", wait_line(group_class, :nina, at: late)
      # Said by her own row, so not above it as well.
      assert_nil GroupClasses::Page.new(group_class.reload, users(:lisa), now: late).intro
      # The spec lets her change way at any time (Decided); now nothing is held for it either.
      assert_equal "automatic", GroupClasses::Page.new(group_class, users(:nina), now: late).my_wait_rows.sole.other_way
      change_way(group_class, :nina, "automatic", at: late)
      assert_equal [ "automatic", 3 ], [ wait_of(:nina).way, fake.held.size ]
      assert_equal "class_list_closed", refusal { queue_up(group_class, :alex, at: late) }
      assert_equal :joined, join(group_class, :alex, at: late).status
      assert_equal 4, fake.held.size
    end
  end

  test "a weekly class with no place every week: in the last 3 hours, whoever is in line joins the free place for that week only" do
    with_payments do |fake|
      group_class = full_weekly
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      late = t("2026-12-16 05:01")
      page = ->(user) { GroupClasses::Page.new(group_class.reload, users(user), now: late) }
      send_form = lambda do |user, read|
        travel_to(late) do
          GroupClasses::Join.new(group_class, users(user), now: late, myself: true, one_week: read.one_week_ids, one_week_class: read.group_class.id).call
        end
      end
      assert_not page.(:lisa).join_form?
      leave(group_class, :marcus, at: late)
      give(group_class, at: late)

      assert_equal "Automatic joining has stopped. There's a place now. Join the class to take it.", wait_line(group_class, :lisa, at: late)
      assert_equal "There's a place now. Join the class to take it.", wait_line(group_class, :nina, at: late)
      read = page.(:lisa)
      assert_equal [ true, "There's no place every week just now. Only you can be added, for Wed 16 Dec." ], [ read.join_form?, read.weekly_line ]
      assert_match(/\AWe hold S\$60 on your card for each student now\. .* goes back to your card\.\z/, read.payment_line)
      assert_includes read.cancel_line, "It's less than 24 hours before the class on Wed 16 Dec, so if you join and then cancel that one, you pay for it."
      assert_not page.(:alex).join_form?, "nobody else is offered a week of a class that is full every week"

      held = fake.held.size
      assert_equal :joined, send_form.(:lisa, read).status
      assert_equal [ held + 1, "given", 1 ], [ fake.held.size, wait_of(:lisa).status, own(:lisa).then { |lisa| GroupClassPlace.confirmed.where(learner: lisa).count } ]
      assert_not group_class.group_class_series.members.confirmed.exists?(learner: own(:lisa)), "joined every week"
      assert_equal 1, told(:marcus, "class_place_taken").count
      assert_nil place_of(group_class, :marcus).late_charge_cents
      assert_equal "class_full", refusal { send_form.(:nina, page.(:nina)) }
    end
  end

  test "asked for one week in line, it stays one week when a place every week comes free before the form is sent" do
    group_class = full_weekly
    queue_up(group_class, :lisa, at: now + 1.minute)
    late = t("2026-12-16 05:01")
    leave(group_class, :marcus, at: late)
    ids = GroupClasses::Page.new(group_class.reload, users(:lisa), now: late).one_week_ids
    leave(group_class, :priya, at: late, scope: "every_week")
    # Pressed twice too: she is in line no longer the second time.
    2.times do
      travel_to(late) { GroupClasses::Join.new(group_class.reload, users(:lisa), now: late, myself: true, one_week: ids, one_week_class: group_class.id).call }
      assert_equal [ group_class.id ], GroupClassPlace.confirmed.where(learner: own(:lisa)).pluck(:group_class_id)
    end
    assert_not group_class.group_class_series.members.confirmed.exists?(learner: own(:lisa))
  end

  test "asked for one week in line and off the list before the form is sent: still one week" do
    group_class = full_weekly
    queue_up(group_class, :lisa, at: now + 1.minute)
    late = t("2026-12-16 05:01")
    leave(group_class, :marcus, at: late)
    ids = GroupClasses::Page.new(group_class.reload, users(:lisa), now: late).one_week_ids
    GroupClassWait.where(group_class: group_class).finish!("left", now: late)
    leave(group_class, :priya, at: late, scope: "every_week")
    travel_to(late) { GroupClasses::Join.new(group_class.reload, users(:lisa), now: late, myself: true, one_week: ids, one_week_class: group_class.id).call }
    assert_equal [ group_class.id ], GroupClassPlace.confirmed.where(learner: own(:lisa)).pluck(:group_class_id)
  end

  test "the form sent twice while no place is free every week: the second says they have joined" do
    group_class = full_weekly
    queue_up(group_class, :lisa, at: now + 1.minute)
    late = t("2026-12-16 05:01")
    leave(group_class, :marcus, at: late)
    ids = GroupClasses::Page.new(group_class.reload, users(:lisa), now: late).one_week_ids
    2.times do
      result = travel_to(late) { GroupClasses::Join.new(group_class.reload, users(:lisa), now: late, myself: true, one_week: ids, one_week_class: group_class.id).call }
      assert_equal :joined, result.status
    end
  end

  test "once automatic joining has stopped, choosing it says so" do
    group_class = full_class
    queue_up(group_class, :nina, at: now, way: "tell")
    late = t("2026-12-16 05:01")
    assert_equal "Automatic joining has stopped. We'll tell you when there's a place.",
                 GroupClasses::WaitingList.way_notice(group_class, "automatic", users(:nina), own(:nina).id, now: late)
  end

  test "once the class has started there is no place to wait for: the page offers no waiting list" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now)
    page = ->(at) { GroupClasses::Page.new(group_class.reload, users(:lisa), now: at) }
    assert_equal [ :waiting, 1 ], page.(t("2026-12-16 07:59")).then { [ _1.state, _1.my_wait_rows.size ] }
    assert_equal [ :started, 0 ], page.(t("2026-12-16 08:00")).then { [ _1.state, _1.my_wait_rows.size ] }
  end

  test "the court or meeting point is read by those with a place, not by everyone with the link" do
    group_class = make_class(location_detail: "Court 5")
    join(group_class, :marcus)
    place = ->(user) { GroupClasses::Page.new(group_class.reload, user && users(user), now: now).rows.to_h["Place"] }
    assert_equal [ "Kallang Tennis Centre · Court 5", "Kallang Tennis Centre", "Kallang Tennis Centre" ], [ place.(:marcus), place.(:lisa), place.(nil) ]
  end

  test "what changing the way says speaks to the student, and names a child" do
    group_class = full_class
    queue_up(group_class, :nina, at: now)
    GuardianLink.create!(parent: users(:lisa), learner: learners(:chloe))
    said = ->(way, user, learner) { GroupClasses::WaitingList.way_notice(group_class, way, users(user), learner.id, now: now) }
    assert_equal [ "You'll join automatically when a place opens and you're first in line.", "We'll tell you when there's a place. You won't join automatically." ],
                 %w[automatic tell].map { said.(_1, :nina, own(:nina)) }
    assert_equal [ "Chloe joins automatically when a place opens and it's their turn.", "We'll tell you when there's a place for Chloe. Chloe won't join automatically." ],
                 %w[automatic tell].map { said.(_1, :lisa, learners(:chloe)) }
  end

  test "the last moment of automatic joining is 3 hours before the class" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: t("2026-12-16 05:00"))
      give(group_class, at: t("2026-12-16 05:00"))
      assert in_class?(group_class, :lisa)
    end
  end

  test "tell me: everyone who asked is told once, nothing is held, and the first to join has the place" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      assert_equal "We'll tell you when there's a place.", wait_line(group_class, :lisa, at: now + 3.minutes)

      at = now + 1.hour
      leave(group_class, :marcus, at: at)
      give(group_class, at: at)
      travel_to(at + 10.minutes) { GiveClassPlacesJob.perform_now }

      assert_equal [ 1, 1 ], [ told(:lisa, "class_place_open").count, told(:nina, "class_place_open").count ]
      assert_equal 3, fake.held.size, "telling held a card"
      assert_empty GroupClassPlace.where(learner: [ own(:lisa), own(:nina) ]), "telling gave or started a place"
      assert_equal %w[waiting waiting], [ wait_of(:lisa).status, wait_of(:nina).status ]
      assert_empty told(:daniel, "class_joined").select { _1.data["waiting_list"] }
      assert_equal "There's a place now. Join the class to take it.", wait_line(group_class, :lisa, at: at)

      # Nina, told second, is first to join: she pays as anyone who joins does, and Lisa stays in line.
      assert_equal :joined, join(group_class, :nina, at: at + 11.minutes).status
      assert_equal [ 4, "given", "waiting" ], [ fake.held.size, wait_of(:nina).status, wait_of(:lisa).status ]
      assert_equal "class_full", refusal { join(group_class, :lisa, at: at + 12.minutes) }

      # The next place that opens is told to Lisa again, once.
      leave(group_class, :priya, at: at + 1.hour)
      2.times { give(group_class, at: at + 1.hour) }
      assert_equal 2, told(:lisa, "class_place_open").count
      assert_equal 1, told(:nina, "class_place_open").count
    end
  end

  test "tell me: someone who was never in line can take the place that was told of" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_equal :joined, join(group_class, :alex, at: now + 1.hour).status
      assert_equal "waiting", wait_of(:lisa).status
    end
  end

  test "both kinds in line: the first who joins automatically gets the place and is held, and the others aren't told while one of them is left" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      queue_up(group_class, :nina, at: now + 2.minutes)
      queue_up(group_class, :alex, at: now + 3.minutes)
      assert_equal "You're next in line.", wait_line(group_class, :nina, at: now + 4.minutes)
      assert_equal "1 person is ahead of you.", wait_line(group_class, :alex, at: now + 4.minutes)

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_equal [ true, false, false ], [ in_class?(group_class, :nina), in_class?(group_class, :alex), in_class?(group_class, :lisa) ]
      assert_equal [ users(:nina) ], CardPayment.where(status: "held", created_at: (now + 1.hour)..).map(&:payer)
      assert_empty told(:lisa, "class_place_open")

      leave(group_class, :priya, at: now + 2.hours)
      give(group_class, at: now + 2.hours)
      assert in_class?(group_class, :alex)
      assert_empty told(:lisa, "class_place_open")

      # Nobody who joins automatically is left: now Lisa is told, and nothing of hers is held.
      leave(group_class, :sarah_koh, at: now + 3.hours)
      give(group_class, at: now + 3.hours)
      assert_equal 1, told(:lisa, "class_place_open").count
      assert_empty CardPayment.where(payer: users(:lisa))
      assert_equal 5, fake.held.size
    end
  end

  test "a card that fails is skipped and told, and with nobody else to give it to the rest are told" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      leave(group_class, :marcus, at: now + 1.hour)
      fake.decline_with = "issuer_declined"
      give(group_class, at: now + 1.hour)
      assert_equal "declined", told(:lisa, "class_place_missed").sole.data["reason"]
      assert_equal 1, told(:nina, "class_place_open").count
      assert_empty CardPayment.where(payer: users(:nina))
    end
  end

  test "someone told who is away that day, or whose account is switched off, isn't told" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      queue_up(group_class, :nina, at: now + 2.minutes, way: "tell")
      queue_up(group_class, :alex, at: now + 3.minutes, way: "tell")
      StudentHoliday.create!(learner: own(:lisa), starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), set_by: users(:lisa))
      users(:nina).update_columns(switched_off_at: now + 4.minutes)
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_equal [ 0, 0, 1 ], %i[lisa nina alex].map { told(_1, "class_place_open").count }
      assert_equal %w[waiting left waiting], %i[lisa nina alex].map { wait_of(_1).status }
      assert_empty Notification.where(user: users(:nina))
    end
  end

  test "changing the way: to automatic takes a place that is open at once, to tell stops the place being given" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      queue_up(group_class, :nina, at: now + 2.minutes)
      change_way(group_class, :nina, "tell", at: now + 3.minutes)
      row = GroupClasses::Page.new(group_class, users(:nina), now: now + 4.minutes).my_wait_rows.sole
      assert_equal [ "automatic", "Change to \"Join automatically\"" ], [ row.other_way, row.other_button ]

      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_not in_class?(group_class, :nina)
      assert_equal 3, fake.held.size

      # Sent twice: the place is hers once and her card is held once.
      2.times { change_way(group_class, :lisa, "automatic", at: now + 2.hours) if wait_of(:lisa).status == "waiting" }
      assert in_class?(group_class, :lisa)
      assert_equal [ 4, "given" ], [ fake.held.size, wait_of(:lisa).status ]
      assert_equal 1, told(:lisa, "class_place_given").count
    end
  end

  test "changing to tell while the card is being held: the place isn't hers, what was held is let go, and she is told instead" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: now + 1.hour)
      lisa, learner_id, hold = users(:lisa), own(:lisa).id, fake.method(:confirm_hold)
      fake.define_singleton_method(:confirm_hold) do |*args, **kwargs|
        hold.call(*args, **kwargs).tap { GroupClasses::WaitingList.change_way(group_class, lisa, learner_id, way: "tell", now: Time.current) }
      end
      give(group_class, at: now + 1.hour)

      assert_not in_class?(group_class, :lisa)
      assert_equal [ "waiting", "tell" ], [ wait_of(:lisa).status, wait_of(:lisa).way ]
      assert_equal 3, fake.held.size, "what was held for her is let go"
      assert_empty told(:lisa, "class_place_given")
      assert_equal 1, told(:lisa, "class_place_open").count
    end
  end

  test "leaving the list while the card is being held: the place isn't hers and what was held is let go" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      leave(group_class, :marcus, at: now + 1.hour)
      lisa, learner_id, hold = users(:lisa), own(:lisa).id, fake.method(:confirm_hold)
      fake.define_singleton_method(:confirm_hold) do |*args, **kwargs|
        hold.call(*args, **kwargs).tap { GroupClasses::WaitingList.leave(group_class, lisa, learner_id, now: Time.current) }
      end
      give(group_class, at: now + 1.hour)

      assert_not in_class?(group_class, :lisa)
      assert_equal "left", wait_of(:lisa).status
      assert_equal 3, fake.held.size, "what was held for her is let go"
      assert_empty told(:lisa, "class_place_given")
    end
  end

  test "changing to automatic keeps the place in line, and needs a saved card; an unknown way is refused" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute, way: "tell")
      queue_up(group_class, :nina, at: now + 2.minutes)
      change_way(group_class, :lisa, "automatic", at: now + 3.minutes)
      change_way(group_class, :lisa, "automatic", at: now + 4.minutes)
      assert_equal "You're next in line.", wait_line(group_class, :lisa, at: now + 5.minutes)
      assert_equal "1 person is ahead of you.", wait_line(group_class, :nina, at: now + 5.minutes)

      change_way(group_class, :lisa, "tell", at: now + 6.minutes)
      users(:lisa).payment_cards.update_all(status: "disabled")
      assert_equal "card_needed", refusal { change_way(group_class, :lisa, "automatic", at: now + 7.minutes) }
      assert_equal "class_way", refusal { change_way(group_class, :lisa, "first", at: now + 7.minutes) }
      assert_equal "class_not_in_line", refusal { change_way(group_class, :alex, "tell", at: now + 7.minutes) }
      assert_equal "tell", wait_of(:lisa).way
    end
  end

  test "joining the list needs one of the two ways, and a saved card only to join automatically" do
    with_payments do
      group_class = full_class
      assert_equal "class_way", refusal { queue_up(group_class, :lisa, at: now, way: "") }
      assert_equal "class_way", refusal { queue_up(group_class, :lisa, at: now, way: "first") }
      users(:lisa).payment_cards.update_all(status: "disabled")
      assert_equal "card_needed", refusal { queue_up(group_class, :lisa, at: now, way: "automatic") }
      assert_not GroupClassWait.exists?(payer: users(:lisa))
      queue_up(group_class, :lisa, at: now, way: "tell")
      assert_equal "tell", wait_of(:lisa).way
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
      assert_equal "You didn't get the place in the class on Wed 16 Dec", message.subject
      assert_includes message.lines.first, "There's no card on your account that can be charged, so you didn't get it."
      # The email can wait for the mail server until the class has begun, or whoever missed it has joined.
      assert_equal [ false, true ], [ group_class.starts_at - 1.minute, group_class.starts_at ].map { |time| Emails::Urgent.settled?(note, time) }
      group_class.places.create!(learner: wait_of(:lisa).learner, payer: users(:lisa), status: "confirmed")
      assert Emails::Urgent.settled?(note, group_class.starts_at - 1.minute)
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

  test "the first in line has a card Airwallex refuses: tried again at each run with a new payment, told to staff once" do
    with_payments do |fake|
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      no = ->(*, **) { raise Payments::Unavailable.new("refused", status: 404, code: "resource_not_found") }
      fake.stub(:confirm_hold, no) do
        report = assert_error_reported(Payments::Unavailable) { leave(group_class, :marcus, at: now + 1.hour); give(group_class, at: now + 1.hour) }
        assert_match(/refuses the saved card for class/, report.context[:what_it_means])
        assert_no_error_reported { give(group_class, at: now + 70.minutes) }
      end
      assert_equal [ [ "released", "resource_not_found" ] ] * 2, place_of(group_class, :lisa).card_payments.pluck(:status, :failure_code)

      give(group_class, at: now + 80.minutes)
      assert_equal "confirmed", place_of(group_class, :lisa).status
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

  test "a class whose places can't be given is reported to staff, and the job doesn't fail" do
    with_payments do
      group_class = full_class
      queue_up(group_class, :lisa, at: now + 1.minute)
      reports = GroupClasses::GivePlaces.stub(:new, ->(*, **) { raise KeyError }) do
        capture_error_reports(KeyError) { travel_to(now + 1.hour) { GiveClassPlacesJob.perform_now } }
      end
      assert_equal [ [ "GroupClass #{group_class.id}", true ] ], reports.map { [ _1.context[:places_not_given], _1.handled? ] }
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

  test "a weekly class has a list for each week: it gives that week's place, and no place every week" do
    with_payments do
      first = full_weekly
      series = first.group_class_series
      queue_up(first, :lisa, at: now + 1.minute)
      assert_equal first, wait_of(:lisa).group_class

      leave(first, :priya, at: now + 1.hour)
      give(first, at: now + 1.hour)
      assert_equal [ first ], GroupClassPlace.confirmed.where(learner: own(:lisa)).map(&:group_class)
      assert_equal "given", wait_of(:lisa).status
      note = told(:lisa, "class_place_given").sole
      message = Emails::Urgent.message(note)
      assert_equal "You're in the class on Wed 16 Dec", message.subject
      assert_equal "A place opened, so you're in Beginners' clinic with Daniel on Wed 16 Dec, 8:00 am.", message.lines.first
      assert_equal "https://hicoach.app/g/#{first.shared_code}?week=2026-12-16", message.url
      assert_equal "/my/classes/#{first.id}", Push::Words.for(note).address
      assert_equal "class_full", refusal { join(first, :priya, at: now + 1.hour) }

      # Marcus leaves the weekly class: Lisa has her week and no more, and the place every week is nobody's.
      leave(first, :marcus, at: now + 3.hours, scope: "every_week")
      give(first, at: now + 3.hours)
      assert_not series.members.confirmed.exists?(learner: own(:lisa))
      assert_equal [ first ], GroupClassPlace.confirmed.where(learner: own(:lisa)).map(&:group_class)
      assert_equal 1, GroupClassPlace.confirmed.where(group_class: series.group_classes.order(:starts_at).second).count
    end
  end

  test "a weekly class: someone told of a week's place takes it by changing to automatic" do
    with_payments do |fake|
      first = full_weekly
      queue_up(first, :lisa, at: now + 1.minute, way: "tell")
      leave(first, :priya, at: now + 1.hour)
      give(first, at: now + 1.hour)
      assert_equal 1, told(:lisa, "class_place_open").count
      assert_equal "https://hicoach.app/g/#{first.shared_code}", Emails::Urgent.message(told(:lisa, "class_place_open").sole).url
      assert_equal 2, fake.held.size
      assert_equal "There's a place now. Choose \"Join automatically\" to take it.", wait_line(first, :lisa, at: now + 1.hour)

      change_way(first, :lisa, "automatic", at: now + 2.hours)
      assert in_class?(first, :lisa)
      assert_equal 3, fake.held.size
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

  test "a weekly class with a gap this week only: whoever gave it up can have it back, and a new child is told why they can't" do
    first = full_weekly
    leave(first, :priya, at: now)
    page = GroupClasses::Page.new(first.reload, users(:priya), now: now)
    assert page.can_join?
    assert_equal "There's no place every week just now. Only you can be added, for Wed 16 Dec.", page.weekly_line
    assert_nil page.invite, "a friend was offered a class nobody new fits in"

    add = ->(**who) { GroupClasses::Join.new(first, users(:priya), now: now, **who).call }
    travel_to(now) do
      refused = assert_raises(Requests::Refused) { add.(child_names: [ "Mia" ], child_birth_years: [ "2018" ]) }
      assert_equal [ "class_full", "There aren't enough places every week for everyone you added." ], [ refused.code, refused.message ]
      assert_equal :joined, add.(myself: true).status
    end
    assert in_class?(first, :priya)
  end

  test "the coach cancelling the class ends its list, and those in line are told" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    details = GroupClasses::Details.call(group_class, now: now + 1.hour)
    assert_equal [ { learner_name: users(:lisa).name, learner_age: nil, payer_name: nil, pays_monthly: false, unpaid_line: nil, dispute_line: nil,
                     way_line: "Joins automatically" } ], details[:waiting_list]
    assert_equal "When a place opens, the first in line who chose to join automatically gets it, until 3 hours before the class. " \
                 "The others are told, and the first to join gets it.", details[:waiting_line]
    assert_equal "Its 3 students are told, and nobody is charged. The one on the waiting list is told too.", details[:cancel_line]

    GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: "other", now: now + 1.hour).call
    assert_equal "closed", wait_of(:lisa).status
    assert_equal 1, told(:lisa, "class_wait_ended").count
  end

  test "a parent another parent removes gives up the places in line they took for the child: a place that opens isn't theirs, and nothing is held" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
    give_card(tom)
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: now), tom, now: now)
    group_class, other_week = full_class, make_class(starts_at: "2026-12-17T08:00:00+08:00", capacity: 2, rates: [ { students: 2, hourly_rate_cents: 6000 } ])
    %i[marcus priya].each { join(other_week, _1) }
    wait = lambda do |user, a_class, **who|
      travel_to(now) { GroupClasses::JoinWaitingList.new(a_class, user, way: "automatic", now: now, **who).call }
    end
    wait.(tom, group_class, child_names: [ "Chloe" ])
    wait.(tom, group_class, myself: true)
    wait.(users(:lisa), other_week, child_names: [ "Chloe" ])

    page = Student::ChildrenPage.new(users(:lisa), now: now)
    child = page.children.find { _1.name == "Chloe" }
    assert_includes page.remove_parent_lines(child.parents.sole, child), "Tom's places in line for Chloe are given up. Nothing is charged."
    ParentLinks.remove(users(:lisa), learners(:chloe), tom.id, now: now)

    assert_equal [ [ "Chloe", "Lisa Moh", "waiting" ], [ "Chloe", "Tom Lee", "left" ], [ "Tom Lee", "Tom Lee", "waiting" ] ],
                 GroupClassWait.all.map { [ _1.learner.name, _1.payer.name, _1.status ] }.sort
    GroupClassWait.where(learner: Learner.find_by!(user: tom)).delete_all
    with_payments do |fake|
      leave(group_class, :marcus, at: now + 1.hour)
      give(group_class, at: now + 1.hour)
      assert_empty fake.held
    end
    assert_not group_class.places.exists?(learner: learners(:chloe))
    assert_not Notification.exists?(user: tom, kind: %w[class_place_given class_place_missed])
  end

  test "nobody is in line twice, or when they are in the class already" do
    group_class = full_class
    queue_up(group_class, :lisa, at: now + 1.minute)
    assert_equal "class_in_line", refusal { queue_up(group_class, :lisa, at: now + 2.minutes) }
    assert_equal "class_in_line", refusal { queue_up(group_class, :marcus, at: now + 2.minutes) }
  end
end
