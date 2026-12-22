require "test_helper"

# Lisa and Tom are both parents of Chloe, and Lisa has booked her into a weekly class: 1 hour every
# Wednesday at 8:00 am from 16 Dec, for up to 4 and needing 2, so S$60 is held for a place. When one of
# them gives up a week and Tom adds Chloe back for it, only that week is Tom's (spec, "Small choices
# Joshua left to Claude", 15).
class GroupClasses::OtherParentTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    @tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    travel_to(now) { ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), @tom, now: now) }
    [ lisa, @tom ].each { give_card(_1) }
    @first = make_weekly
    @series = @first.group_class_series
  end

  def make_weekly(**overrides)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }.merge(overrides)
    travel_to(now) { GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call }
  end

  def add_chloe(user, to: @first, at: now, names: [ "Chloe" ], years: [])
    travel_to(at) { GroupClasses::Join.new(to, user, now: at, child_names: names, child_birth_years: years).call }
  end

  def give_up(user, group_class = @first, at: now, scope: "this_class")
    travel_to(at) { GroupClasses::Leave.new(group_class, user, learner_id: chloe.id, scope: scope, now: at).call }
  end

  def run_job(at) = travel_to(at) { ClassPaymentsJob.perform_now }
  def week(date) = @series.group_classes.find_by!(starts_at: t("#{date} 08:00"))
  def member = @series.members.find_by!(learner: chloe)

  # Who pays for each week Chloe has a place in: { "16 Dec" => "Tom", ... }.
  def payers
    @series.group_classes.order(:starts_at).filter_map do |c|
      place = c.places.confirmed.find_by(learner: chloe)
      [ c.starts_at.in_time_zone.strftime("%-d %b"), Copy.first_name(place.payer.name) ] if place
    end.to_h
  end

  # What is held on whose card now: [[ "Tom", "16 Dec" ], ...].
  def holds
    CardPayment.where(status: "held").for_classes.includes(:payer, group_class_place: :group_class).map do |payment|
      [ Copy.first_name(payment.payer.name), payment.group_class_place.group_class.starts_at.in_time_zone.strftime("%-d %b") ]
    end.sort
  end

  test "Tom adds Chloe back for one week: he pays for that week only, and the weekly class and its later weeks stay Lisa's" do
    with_payments do |fake|
      add_chloe(lisa)
      assert_equal [ [ "Lisa", "16 Dec" ] ], holds
      give_up(lisa)
      assert_equal :joined, add_chloe(@tom).status

      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      assert_equal [ lisa, "confirmed" ], [ member.payer, member.status ]
      assert_equal [ [ "Tom", "16 Dec" ] ], holds
      assert_equal 1, fake.held.size

      # The weeks made later are Lisa's, and so are the holds and the charges for them.
      travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
      assert_equal "Lisa", payers["13 Jan"]
      run_job(t("2026-12-16 09:00"))
      run_job(t("2026-12-17 08:05"))
      assert_equal [ [ "Lisa", "23 Dec" ] ], holds
      run_job(t("2026-12-23 09:00"))
      charged = CardPayment.where(status: "charged").order(:created_at).map { [ _1.payer.name, _1.group_class_place.group_class.starts_at ] }
      assert_equal [ [ "Tom Lee", @first.starts_at ], [ lisa.name, week("2026-12-23").starts_at ] ], charged
    end
  end

  test "Lisa's hold on another week is left alone when Tom adds Chloe back for one" do
    with_payments do |fake|
      add_chloe(lisa)
      at = t("2026-12-17 09:00")
      run_job(at)                                      # the hold for 23 Dec, 6 days before it
      hold = CardPayment.find_by!(group_class_place: week("2026-12-23").places)
      give_up(lisa, week("2026-12-30"), at: at)
      add_chloe(@tom, to: week("2026-12-30"), at: at)

      assert_equal({ "16 Dec" => "Lisa", "23 Dec" => "Lisa", "30 Dec" => "Tom", "6 Jan" => "Lisa" }, payers)
      run_job(at + 5.minutes)
      assert_equal [ "held", lisa ], [ hold.reload.status, hold.payer ]
      assert_includes fake.held.map(&:first), hold.intent_id
      run_job(t("2026-12-24 08:05"))
      assert_includes holds, [ "Tom", "30 Dec" ]
    end
  end

  test "other weeks Lisa gave up stay given up: Tom takes only the one he adds" do
    add_chloe(lisa)
    [ @first, week("2026-12-30") ].each { give_up(lisa, _1) }
    add_chloe(@tom)
    assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
  end

  test "Lisa adds back a week Tom had: it is hers again, and a week he still has stays his" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa)
      add_chloe(@tom)
      give_up(@tom)
      add_chloe(lisa)
      assert_equal %w[Lisa], payers.values.uniq
      assert_equal [ [ "Lisa", "16 Dec" ] ], holds

      # Tom has 23 Dec. Lisa gives up 16 Dec and 30 Dec and joins again: both are hers, as before, and 23 Dec stays Tom's.
      give_up(lisa, week("2026-12-23"))
      add_chloe(@tom, to: week("2026-12-23"))
      [ @first, week("2026-12-30") ].each { give_up(lisa, _1) }
      add_chloe(lisa)
      assert_equal({ "16 Dec" => "Lisa", "23 Dec" => "Tom", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      assert_equal lisa, member.payer
    end
  end

  test "a week Lisa's paid month covers costs Tom nothing, and the page doesn't say he pays for it" do
    with_payments do |fake|
      travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
      give_up(lisa)
      assert_equal "Joining gives you a place in the class every week.", GroupClasses::Page.new(@first.reload, @tom, now: now).weekly_line
      add_chloe(@tom)
      run_job(now + 5.minutes)
      assert_empty fake.held
      assert_equal [ lisa, true ], [ member.payer, member.pays_monthly ]
      assert_equal %w[Lisa], payers.except("16 Dec").values.uniq
    end
  end

  test "the other way round: a weekly class Tom booked stays his when Lisa adds Chloe back for one week" do
    add_chloe(@tom)
    give_up(@tom)
    add_chloe(lisa)
    assert_equal({ "16 Dec" => "Lisa", "23 Dec" => "Tom", "30 Dec" => "Tom", "6 Jan" => "Tom" }, payers)
    assert_equal @tom, member.payer
  end

  test "with nobody booked for every week, Tom joins the whole weekly class and pays for all of it" do
    add_chloe(lisa)
    give_up(lisa, scope: "every_week")
    add_chloe(@tom)
    assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Tom", "30 Dec" => "Tom", "6 Jan" => "Tom" }, payers)
    assert_equal [ @tom, "confirmed" ], [ member.payer, member.status ]
  end

  test "Tom adds Chloe back and a new child at once: Chloe for the week, the new child every week" do
    add_chloe(lisa)
    give_up(lisa)
    add_chloe(@tom, names: [ "Chloe", "Max" ], years: [ nil, 2018 ])
    max = Learner.find_by!(name: "Max")
    assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
    assert_equal [ 4, [ @tom.id ] ], GroupClassPlace.confirmed.where(learner: max).then { [ _1.count, _1.distinct.pluck(:payer_id) ] }
    assert_equal @tom, @series.members.confirmed.find_by!(learner: max).payer
    assert_equal [ [ "Chloe" ], [ "Chloe", "Max" ] ], Notification.where(kind: "class_joined").map { _1.data["learner_names"].sort }.sort
  end

  test "the bank approves Tom's payment first: once it is approved, only that week is his" do
    with_payments do |fake|
      add_chloe(lisa)
      give_up(lisa)
      fake.needs_action = true
      result = add_chloe(@tom)
      assert_equal :needs_approval, result.status
      assert_equal({ "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      travel_to(now + 2.minutes) do
        approval = Payments::ClassApproval.new(result.place, @tom, now: Time.current)
        intent = approval.start.fetch(:intent_id)
        fake.approve(intent)
        approval.finish(intent)
      end
      assert_equal [ [ "Tom", "16 Dec" ] ], holds
      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      assert_equal lisa, member.payer
    end
  end

  test "a week from the waiting list, joined automatically by Tom, is his and no other is" do
    others = %i[marcus priya sarah_koh].each { give_card(users(_1)) }
    with_payments do
      add_chloe(lisa)
      give_up(lisa)
      # The week fills up: someone with that week's place only.
      others.each { |name| travel_to(now) { GroupClasses::Join.new(@first, users(name), now: now, myself: true).call } }
      @first.places.create!(learner: learners(:nina), payer: users(:nina), status: "confirmed")
      travel_to(now + 1.minute) do
        GroupClasses::JoinWaitingList.new(@first, @tom, way: "automatic", now: Time.current, child_names: [ "Chloe" ]).call
      end
      travel_to(now + 1.hour) do
        GroupClasses::Leave.new(@first, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
        GiveClassPlacesJob.perform_now(@first.id)
      end
      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      assert_equal lisa, member.payer
      assert_includes holds, [ "Tom", "16 Dec" ]
    end
  end

  test "Tom's declined cards for weeks he added don't end the weekly class Lisa booked" do
    with_payments do |fake|
      add_chloe(lisa)
      %w[2026-12-23 2026-12-30 2027-01-06].each do |date|
        give_up(lisa, week(date))
        add_chloe(@tom, to: week(date))
      end
      fake.decline_with = "issuer_declined"
      %w[2026-12-17 2026-12-24 2026-12-31].each { run_job(t("#{_1} 09:00")) }
      lost = Notification.where(user: @tom, kind: "class_place_lost").order(:created_at)
      assert_equal [ false, false, false ], lost.map { _1.data["weekly_ended"] }
      assert_equal [ lisa, "confirmed" ], [ member.payer, member.status ]
    end
  end

  test "the page says Tom's is this week only, and who pays for the others" do
    line = ->(user) { GroupClasses::Page.new(@first.reload, user, now: now).weekly_line }
    add_chloe(lisa)
    assert_equal "Joining gives you a place in the class every week.", line.(@tom)
    give_up(lisa)
    assert_equal "Joining gives you a place in the class every week. Adding Chloe back is for Wed 16 Dec only: you pay for that class, " \
                 "and Lisa still pays for the other weeks.", line.(@tom)
    assert_equal "Joining gives you a place in the class every week.", line.(lisa)
  end
end
