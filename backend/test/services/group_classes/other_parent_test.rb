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

  # The check for too few students isn't what is tried here: it counts as done.
  def run_job(at)
    GroupClass.where(night_checked_at: nil).update_all(night_checked_at: now)
    travel_to(at) { ClassPaymentsJob.perform_now }
  end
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

  # What each parent was told about places given up: [[ kind, words ], ...].
  def told(user) = Notification.where(user: user, kind: %w[class_left_by_parent class_late_charge]).order(:created_at, :id).pluck(:kind, :body)

  # Lisa's holiday gave up 23 and 30 Dec, she cancelled the entire series, and Tom booked Chloe in anew.
  test "a holiday removed after Tom took over the weekly class gives its weeks back on Tom's card, not Lisa's" do
    with_payments do
      add_chloe(lisa)
      holiday = travel_to(now) { StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2027, 1, 1), now: now).call.sole }
      give_up(lisa, at: now + 1.hour, scope: "every_week")
      add_chloe(@tom, at: now + 2.hours)
      assert_equal({ "16 Dec" => "Tom", "6 Jan" => "Tom" }, payers)

      later = now + 3.hours
      done = travel_to(later) { StudentHolidays::Change.new(holiday, by: lisa, now: later).call }
      assert_equal [ @tom ], done.class_back.map(&:payer).uniq
      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Tom", "30 Dec" => "Tom", "6 Jan" => "Tom" }, payers)
      assert Notification.exists?(user: @tom, kind: "student_holiday_removed"), "the parent who now pays is told"
      run_job(t("2026-12-18 10:00"))
      assert_equal [ [ "Tom", "23 Dec" ] ], holds
    end
  end

  # The same, with 16 Dec given up inside Daniel's 72 hours: Lisa pays for that place, so removing the holiday doesn't
  # give Tom one as well.
  test "a week a holiday gave up late stays paid by Lisa alone after Tom took over the weekly class" do
    coach.update!(cancellation_window_hours: 72)
    first = make_weekly(starts_at: "2026-12-16T10:00:00+08:00")
    paid = ->(user) { CardPayment.where(payer: user, status: "charged").sum(:charged_cents) }
    late = t("2026-12-14 10:00")
    with_payments do
      add_chloe(lisa, to: first)
      holiday = travel_to(late) { StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 25), now: late).call.sole }
      give_up(lisa, first, at: late + 1.hour, scope: "every_week")
      second = first.group_class_series.group_classes.order(:starts_at).second
      add_chloe(@tom, to: second, at: late + 2.hours)
      travel_to(late + 3.hours) { StudentHolidays::Change.new(holiday, by: lisa, now: Time.current).call }

      run_job(t("2026-12-16 11:05"))
      assert_equal [ 6000, 0 ], [ paid.(lisa), paid.(@tom) ]
      assert_equal [ 5684 ], CoachEarning.where(coach_profile: coach, source: "class_charge").pluck(:amount_cents)
      assert_equal [ @tom ], second.places.confirmed.map(&:payer)
      run_job(t("2026-12-17 11:00"))
      assert_equal [ [ @tom, 6000 ] ], CardPayment.where(status: "held", group_class_place: second.places).map { [ _1.payer, _1.amount_cents ] }
      assert_empty CardPayment.where(payer: @tom, group_class_place: first.places)
    end
  end

  test "a week Tom added Chloe back for stays Tom's when a holiday that gave it up is removed" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa, week("2026-12-23"))
      add_chloe(@tom, to: week("2026-12-23"), at: now + 1.hour)
      set_at = now + 2.hours
      holiday = travel_to(set_at) { StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2027, 1, 1), now: set_at).call.sole }
      assert_equal({ "16 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      later = now + 3.hours
      travel_to(later) { StudentHolidays::Change.new(holiday, by: lisa, now: later).call }
      assert_equal({ "16 Dec" => "Lisa", "23 Dec" => "Tom", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
    end
  end

  test "a holiday Lisa sets tells Tom of the week he pays for only" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa, week("2026-12-23"))
      add_chloe(@tom, to: week("2026-12-23"), at: now + 1.hour)
      set_at = now + 2.hours
      travel_to(set_at) { StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2027, 1, 1), now: set_at).call }
      note = Notification.find_by!(user: @tom, kind: "student_holiday_set")
      assert_equal [ "2026-12-23T08:00:00+08:00" ], note.data["classes"].map { _1["starts_at"] }
    end
  end

  test "with two children called Tan, Lisa is told which one's class Tom cancelled" do
    GuardianLink.create!(parent: lisa, learner: Learner.create!(name: "Tan Wei Ling"))
    with_payments do
      add_chloe(lisa)
      chloe.update!(name: "Tan Wei Ming")
      give_up(@tom)
      assert_equal "Tom cancelled Tan Wei Ming's class", Notification.where(user: lisa, kind: "class_left_by_parent").sole.title
    end
  end

  test "Tom gives up a place Lisa pays for: she is told once, and nobody is told of their own" do
    with_payments do
      add_chloe(lisa)
      give_up(@tom)
      assert_equal [ [ "class_left_by_parent", "Tom cancelled Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am. Nothing is charged." ] ], told(lisa)
      assert_empty told(@tom)
      assert_no_difference -> { Notification.where(user: lisa).count } do
        assert_raises(Requests::Refused) { give_up(@tom) }
        give_up(lisa, week("2026-12-23"))
      end
      assert_equal [ nil, nil ], Notification.where(user: lisa, kind: "class_left_by_parent").sole.values_at(:emailed_at, :sent_at)
      assert_empty told(@tom), "the other parent isn't told when the one who pays changes it"
    end
  end

  test "given up late, the one who pays is told who did it and what it costs, once" do
    with_payments do
      add_chloe(lisa)
      give_up(@tom, at: t("2026-12-15 12:00"))
      assert_equal [ [ "class_late_charge", "Tom cancelled Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am after free cancellation ended, " \
                                            "so you pay S$60 for it. If the class still fills up, you pay nothing." ] ], told(lisa)
      assert_empty told(@tom)
    end
  end

  test "the entire series: Lisa hears of the weekly class she booked, and of the late week's cost; Tom's own week isn't news to him" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa, week("2026-12-23"))
      add_chloe(@tom, to: week("2026-12-23"))
      give_up(@tom, at: t("2026-12-15 12:00"), scope: "every_week")
      assert_equal [ "Tom cancelled Chloe's place in Beginners' clinic from Wed 16 Dec on.",
                     "Tom cancelled Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am after free cancellation ended, so you pay S$60 for it. " \
                     "If the class still fills up, you pay nothing." ], told(lisa).map(&:last).sort_by(&:size)
      assert_empty told(@tom)
    end
  end

  test "Lisa ends the entire series: Tom hears only of the week he pays for" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa, week("2026-12-23"))
      add_chloe(@tom, to: week("2026-12-23"))
      give_up(lisa, scope: "every_week")
      assert_equal [ [ "class_left_by_parent", "Lisa cancelled Chloe's place in Beginners' clinic on Wed 23 Dec, 8:00 am. Nothing is charged." ] ], told(@tom)
      assert_empty told(lisa)
    end
  end

  test "a holiday Tom sets tells Lisa in its own notice only" do
    add_chloe(lisa)
    travel_to(now) { StudentHolidays::Set.new(@tom, learners: [ chloe ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), now: now).call }
    assert_empty told(lisa)
    assert_equal 1, Notification.where(user: lisa, kind: "student_holiday_set").count
  end

  test "Tom adds Chloe back for one week: he pays for that week only, and the weekly class and its later weeks stay Lisa's" do
    with_payments do |fake|
      add_chloe(lisa)
      assert_equal [ [ "Lisa", "16 Dec" ] ], holds
      give_up(lisa)
      assert_equal :joined, add_chloe(@tom).status

      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      assert_equal [ lisa, "confirmed" ], [ member.payer, member.status ]
      run_job(now + 5.minutes)                         # lets Lisa's hold for the week she gave up go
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
      run_job(now + 5.minutes)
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
      run_job(now + 5.minutes)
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

  # Tom's payment, approved by his bank at `at`; the block is what happens after he asked to join.
  def approve(fake, place, at:)
    travel_to(at) do
      intent = Payments::ClassApproval.new(place, @tom, now: at).start.fetch(:intent_id)
      fake.approve(intent)
      yield intent if block_given?
    end
  end

  test "Lisa ends the weekly class before Tom's bank approves: he still gets that one week, on the page or from the job" do
    [ true, false ].each do |on_the_page|
      ActiveRecord::Base.transaction(requires_new: true) do
        with_payments do |fake|
          add_chloe(lisa)
          give_up(lisa)
          fake.needs_action = true
          place = add_chloe(@tom).place
          give_up(lisa, week("2026-12-23"), at: now + 1.minute, scope: "every_week")
          approve(fake, place, at: now + 2.minutes) do |intent|
            Payments::ClassApproval.new(place, @tom, now: Time.current).finish(intent) if on_the_page
          end
          unless on_the_page
            # He closed the page: only Airwallex knows, and the job finishes it.
            travel_to(now + 3.minutes) { place.card_payments.open.each { Payments::Sync.new(_1, now: Time.current).call } }
            run_job(now + 5.minutes)
          end
          assert_equal({ "16 Dec" => "Tom" }, payers)
          assert_equal [ lisa, "cancelled" ], [ member.payer, member.status ]
          travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
          assert_equal({ "16 Dec" => "Tom" }, payers)
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "Lisa ends the weekly class after Tom opened the page: the page's word for one week holds, with a new child every week" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa)
      assert_equal [ chloe.id ], GroupClasses::Page.new(@first.reload, @tom, now: now).one_week_ids
      give_up(lisa, week("2026-12-23"), at: now + 1.minute, scope: "every_week")
      assert_empty GroupClasses::Page.new(@first.reload, @tom, now: now + 1.minute).one_week_ids
      told_before = Notification.where(kind: "class_joined").count
      # Sent twice, as a double tap is.
      2.times do
        travel_to(now + 2.minutes) do
          GroupClasses::Join.new(@first, @tom, now: Time.current, child_names: [ "Chloe", "Max" ], child_birth_years: [ nil, 2018 ],
                                 one_week: [ chloe.id ], one_week_class: @first.id).call
        end
      end
      assert_equal 1, Notification.where(kind: "class_joined").count - told_before
      assert_equal({ "16 Dec" => "Tom" }, payers)
      assert_equal "cancelled", member.status
      assert_equal @tom, @series.members.confirmed.sole.payer
      assert_equal 4, GroupClassPlace.confirmed.where(learner: Learner.find_by!(name: "Max")).count
    end
  end

  test "asking for one week is only for a student the other parent booked every week" do
    travel_to(now) do
      GroupClasses::Join.new(@first, @tom, now: now, child_names: [ "Chloe" ], one_week: [ chloe.id ], one_week_class: @first.id).call
    end
    assert_equal %w[Tom], payers.values.uniq
    assert_equal 4, payers.size
    assert_equal "confirmed", member.status
  end

  test "Lisa cancelled the entire series and keeps December: a class after it is joined as anyone joins, by either of them" do
    [ lisa, @tom ].each do |user|
      ActiveRecord::Base.transaction(requires_new: true) do
        with_payments do
          travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
          give_up(lisa, at: now + 1.hour, scope: "every_week")
          assert_equal Date.new(2026, 12, 31), member.leaves_on
          travel_to(t("2026-12-30 03:23")) { ExtendWeeklyClassesJob.perform_now }
          at = t("2026-12-31 10:00")
          jan = week("2027-01-06")
          assert_equal jan, @series.class_to_show(at)
          assert_equal "Joining gives you a place in the class every week.", GroupClasses::Page.new(jan, user, now: at).weekly_line

          add_chloe(user, to: jan, at: at)
          run_job(t("2027-01-01 00:05"))
          assert_equal [ user, "confirmed", nil, false ], [ member.payer, member.status, member.leaves_on, member.pays_monthly ]
          assert_equal [ user.name.split.first ], payers.except("16 Dec", "23 Dec", "30 Dec").values.uniq
          assert_operator payers.size, :>, 5
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  test "a week Lisa comes back to before the last day paid for doesn't bring back the weeks after it" do
    with_payments do
      travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
      give_up(lisa, at: now + 1.hour, scope: "every_week")
      give_up(lisa, at: now + 2.hours)
      assert_equal %w[23\ Dec 30\ Dec], payers.keys
      add_chloe(lisa, at: now + 3.hours)
      assert_equal [ "16 Dec", "23 Dec", "30 Dec" ], payers.keys
      assert_equal Date.new(2026, 12, 31), member.leaves_on
    end
  end

  test "in a week Lisa's paid month covers, the page says it costs nothing, and holds are for anyone else" do
    with_payments do
      travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
      rest = "When the class ends you pay the price for the number of students in it, and the rest goes back to your card."
      line = ->(user) { GroupClasses::Page.new(@first.reload, user, now: now).payment_line }
      assert_equal "We hold S$60 on your card for each student now. #{rest} For each week after this one, we hold it 6 days before the class.", line.(@tom)
      give_up(lisa)
      assert_equal "Adding Chloe back costs nothing: the month Lisa paid for covers Wed 16 Dec. For anyone else you add, " \
                   "we hold S$60 on your card for each student now. #{rest}", line.(@tom)
      assert_equal "Adding Chloe back costs nothing: the month you paid for covers Wed 16 Dec. For anyone else you add, " \
                   "we hold S$60 on your card for each student now. #{rest}", line.(lisa)
    end
  end

  test "the coach cancels a week Lisa's paid month covers that Tom added: both are told, and Lisa's share goes back" do
    with_payments do
      travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
      give_up(lisa)
      add_chloe(@tom)
      result = travel_to(now + 1.hour) { GroupClasses::Cancel.new(coach, @first, scope: "this_class", reason: "other", now: Time.current).call }
      assert_equal [ "Tom Lee", lisa.name ], result.told_names
      toms, lisas = [ @tom, lisa ].map { Notification.where(user: _1, kind: "class_cancelled").sole }
      assert_nil toms.data["month_back_cents"]
      assert_equal [ 3600, [ "Chloe" ], 1 ], [ lisas.data["month_back_cents"], lisas.data["learner_names"], lisas.data["starts_at"].size ]
      travel_to(now + 1.hour) do
        assert_includes Push::Words.for(lisas).body, "S$36 of the month you paid goes back to your card."
        assert_not_includes Push::Words.for(toms).body, "month"
      end
    end
  end

  # Tom's week given up for a holiday Lisa sets, and back when it is removed.
  def holiday_on_toms_week
    add_chloe(lisa)
    give_up(lisa)
    add_chloe(@tom)
    travel_to(now + 1.hour) do
      StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), now: Time.current).call
    end
    assert_nil payers["16 Dec"]
    StudentHoliday.where(learner: chloe).sole
  end

  def told_of_removal(user) = Notification.where(user: user, kind: "student_holiday_removed")

  test "a holiday Lisa removes brings back the week Tom added: his card is held again, so he is told" do
    with_payments do
      holiday = holiday_on_toms_week
      run_job(now + 65.minutes)
      assert_empty holds
      travel_to(now + 2.hours) { StudentHolidays::Change.new(holiday, by: lisa, now: Time.current).call }
      run_job(now + 125.minutes)
      assert_equal "Tom", payers["16 Dec"]
      assert_equal [ [ "Tom", "16 Dec" ] ], holds
      assert_equal [ @first.id ], told_of_removal(@tom).sole.data["back_classes"].map { _1["group_class_id"] }
    end
  end

  test "a holiday Tom removes brings back his own week: Lisa isn't told of a week that isn't hers" do
    with_payments do
      holiday = holiday_on_toms_week
      travel_to(now + 2.hours) { StudentHolidays::Change.new(holiday, by: @tom, now: Time.current).call }
      assert_equal "Tom", payers["16 Dec"]
      assert_empty told_of_removal(lisa)
    end
  end

  test "a holiday over Tom's week and one of Lisa's: each is told of their own" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa)
      add_chloe(@tom)
      travel_to(now + 1.hour) do
        StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 23), now: Time.current).call
      end
      holiday = StudentHoliday.where(learner: chloe).sole
      travel_to(now + 2.hours) { StudentHolidays::Change.new(holiday, by: @tom, now: Time.current).call }
      assert_equal [ week("2026-12-23").id ], told_of_removal(lisa).sole.data["back_classes"].map { _1["group_class_id"] }
      assert_equal %w[Tom Lisa], payers.values_at("16 Dec", "23 Dec")
    end
  end

  # The one whose card is charged is the one the place is written down for.
  def charged = CardPayment.where(status: "charged").map { [ _1.payer.name, _1.group_class_place.payer.name, _1.charged_cents ] }

  test "Lisa joins the weekly class anew while Tom has one week of it: that week stays his, on his card" do
    with_payments do |fake|
      add_chloe(lisa)
      give_up(lisa)
      fake.needs_action = true
      place = add_chloe(@tom).place
      give_up(lisa, week("2026-12-23"), at: now + 1.minute, scope: "every_week")
      travel_to(now + 2.minutes) do
        approval = Payments::ClassApproval.new(place, @tom, now: Time.current)
        intent = approval.start[:intent_id]
        fake.approve(intent)
        approval.finish(intent)
      end
      fake.needs_action = false
      assert_equal({ "16 Dec" => "Tom" }, payers)

      add_chloe(lisa, at: now + 1.hour)
      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      assert_equal lisa, member.payer
      run_job(now + 2.hours)
      assert_equal [ [ "Tom", "16 Dec" ] ], holds
      run_job(t("2026-12-16 09:05"))
      assert_equal [ [ "Tom Lee", "Tom Lee", 6000 ] ], charged
    end
  end

  test "a week Tom has from the waiting list stays his when Lisa joins the weekly class" do
    with_payments do
      travel_to(now) { CoachLock.with(coach) { GroupClasses::TakePlaces.call([ chloe ], payer: @tom, classes: [ @first ], now: now) } }
      run_job(now + 5.minutes)
      add_chloe(lisa, at: now + 1.hour)
      assert_equal({ "16 Dec" => "Tom", "23 Dec" => "Lisa", "30 Dec" => "Lisa", "6 Jan" => "Lisa" }, payers)
      run_job(t("2026-12-16 09:05"))
      assert_equal [ [ "Tom Lee", "Tom Lee", 6000 ] ], charged
    end
  end

  test "Tom's card is declined for a week Lisa's holiday gave up: when she removes the holiday the week is hers again" do
    with_payments do |fake|
      add_chloe(lisa)
      travel_to(now + 1.hour) do
        StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 16), ends_on: Date.new(2026, 12, 16), now: Time.current).call
      end
      fake.decline_with = "issuer_declined"
      assert_raises(Requests::Refused) { add_chloe(@tom, at: now + 2.hours) }
      fake.decline_with = nil
      travel_to(now + 3.hours) { StudentHolidays::Change.new(StudentHoliday.where(learner: chloe).sole, by: lisa, now: Time.current).call }
      assert_equal %w[Lisa], payers.values.uniq
      assert_empty told_of_removal(@tom)
      run_job(now + 4.hours)
      assert_equal [ [ "Lisa", "16 Dec" ] ], holds
      run_job(t("2026-12-16 09:05"))
      assert_equal [ [ lisa.name, lisa.name, 6000 ] ], charged
    end
  end

  test "Tom never gets the place on Lisa's hold, when the job runs while his card is asked" do
    with_payments do |fake|
      add_chloe(lisa)
      give_up(lisa, at: now + 1.minute)
      travel_to(now + 2.minutes) do
        fake.define_singleton_method(:confirm_hold) do |*args, **options|
          ClassPaymentsJob.perform_now unless @ran.tap { @ran = true }
          super(*args, **options)
        end
        assert_equal :joined, GroupClasses::Join.new(@first, @tom, now: Time.current, child_names: [ "Chloe" ]).call.status
      end
      run_job(now + 10.minutes)
      assert_equal [ [ "Tom", "16 Dec" ] ], holds
      run_job(t("2026-12-16 09:05"))
      assert_equal [ [ "Tom Lee", "Tom Lee", 6000 ] ], charged
    end
  end

  test "the page said Wed 16 Dec only: sent after that class started, it is refused, not made for the week after" do
    with_payments do
      add_chloe(lisa)
      [ @first, week("2026-12-23") ].each { give_up(lisa, _1) }
      promised = GroupClasses::Page.new(@first.reload, @tom, now: t("2026-12-16 07:58")).one_week_ids
      assert_equal [ chloe.id ], promised
      at = t("2026-12-16 08:01")
      refused = assert_raises(Requests::Refused) do
        travel_to(at) do
          GroupClasses::Join.new(@series.reload.class_to_show(at), @tom, now: at, child_names: [ "Chloe" ], one_week: promised, one_week_class: @first.id).call
        end
      end
      assert_equal "class_closed", refused.code
      assert_equal %w[Lisa], payers.values.uniq
      assert_nil payers["23 Dec"]
    end
  end

  test "Tom joins afresh after Lisa's paid month: he isn't told of a month that wasn't his" do
    with_payments do
      travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
      give_up(lisa, at: now + 1.hour, scope: "every_week")
      assert_equal Date.new(2026, 12, 31), member.leaves_on
      travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
      add_chloe(@tom, to: week("2027-01-06"), at: t("2026-12-30 09:00"))
      assert_equal [ @tom, "Tom" ], [ member.payer, payers["6 Jan"] ]
      run_job(t("2026-12-30 09:05"))
      assert_empty Notification.where(kind: "class_month_ending")
    end
  end

  test "weather stops a week Lisa's month covers and Tom took back: both are told whose month it is" do
    with_payments do
      travel_to(now) { give_month(@series, learner: chloe, payer: lisa, now: now) }
      give_up(lisa)
      add_chloe(@tom)
      at = t("2026-12-16 08:25")
      stop = travel_to(at) { GroupClasses::WeatherStop.new(@first.reload, now: at).then { |s| s.report(stopped_at: s.options[:stop_times].first[:stopped_at]) } }
      assert stop
      told = Notification.where(kind: "class_weather_stopped").to_h { [ _1.user, _1.body ] }
      assert_equal [ lisa, @tom ].to_set, told.keys.to_set
      assert told[lisa].end_with?("You pay monthly, so nothing comes back for it."), told[lisa]
      assert told[@tom].end_with?("Lisa pays monthly, so nothing comes back for it."), told[@tom]
    end
  end

  test "a month Lisa was still paying for goes through while Tom has that week: his hold goes, and the coach earns once" do
    with_payments do |fake|
      travel_to(now) { CoachLock.with(coach) { GroupClasses::TakePlaces.call([ chloe ], payer: @tom, classes: [ @first ], now: now) } }
      run_job(now + 5.minutes)
      assert_equal [ [ "Tom", "16 Dec" ] ], holds
      travel_to(now + 6.minutes) do
        month = give_month(@series, learner: chloe, payer: lisa, now: now + 6.minutes, status: "starting")
        fake.approve(GroupClasses::PayMonth.new(month, now: Time.current).start[:intent_id])
        GroupClasses::PayMonth.settle(month.reload, now: Time.current)
      end
      assert @first.places.confirmed.find_by!(learner: chloe).monthly
      run_job(now + 10.minutes)
      assert_empty holds.select { _2 == "16 Dec" }
      run_job(t("2026-12-16 09:05"))
      assert_empty CardPayment.for_classes.where(status: "charged")
      assert_equal 1, CoachEarning.where(group_class_place: @first.places).count
    end
  end

  test "a week the holiday gave up and Tom then added and cancelled comes back as Lisa's" do
    with_payments do
      add_chloe(lisa)
      holiday = take_holiday("2026-12-16", at: now + 1.hour)
      add_chloe(@tom, at: now + 2.hours)
      give_up(@tom, at: now + 3.hours)
      run_job(now + 4.hours)
      remove_holiday(holiday, at: now + 5.hours)
      run_job(now + 6.hours)
      assert_equal "Lisa", payers["16 Dec"]
      assert_equal [ [ "Lisa", "16 Dec" ] ], holds
    end
  end

  test "Tom's declined try at a week made during the holiday doesn't lose it for Lisa" do
    with_payments do |fake|
      add_chloe(lisa)
      holiday = take_holiday("2027-01-13", at: now + 1.hour)
      travel_to(t("2026-12-20 03:23")) { ExtendWeeklyClassesJob.perform_now }
      assert_nil payers["13 Jan"]
      fake.decline_with = "issuer_declined"
      assert_raises(Requests::Refused) { add_chloe(@tom, to: week("2027-01-13"), at: t("2027-01-09 09:00")) }
      fake.decline_with = nil
      remove_holiday(holiday, at: t("2027-01-10 09:00"))
      assert_equal "Lisa", payers["13 Jan"]
    end
  end

  test "the history of a class Chloe started names the parent who cancelled it, not the one who had her place before" do
    with_payments do
      [ @first, @series ].each { _1.update!(started_by: chloe) }
      add_chloe(lisa)
      # Lisa's card lost her the place.
      @first.places.find_by!(learner: chloe).update!(status: "cancelled", cancelled_at: now + 5.minutes, cancelled_reason: "card")
      add_chloe(@tom, at: now + 1.hour)
      give_up(@tom, at: now + 2.hours)
      assert_equal [ "cancelled", "starter" ], @first.reload.values_at(:status, :cancelled_reason)
      assert_equal @tom, @first.events.find_by!(kind: "cancelled").user
    end
  end

  test "weather stops a week Tom pays for: Lisa's page says Tom pays, and Tom's says he does" do
    with_payments do
      add_chloe(lisa)
      give_up(lisa)
      add_chloe(@tom, at: now + 1.minute)
      at = t("2026-12-16 08:30")
      travel_to(at) { GroupClasses::WeatherStop.new(@first.reload, now: at).report(stopped_at: at) }
      line = ->(user) { GroupClasses::Page.new(@first.reload, user, now: at).weather_line }
      assert_equal "Weather stopped the class at 8:30 am. 30 min counts as played, so Tom pays S$30.", line.call(lisa)
      assert_equal "Weather stopped the class at 8:30 am. 30 min counts as played, so you pay S$30.", line.call(@tom)
    end
  end

  def take_holiday(day, at:)
    date = Date.iso8601(day)
    travel_to(at) { StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: date, ends_on: date, now: at).call }
    StudentHoliday.where(learner: chloe).sole
  end

  def remove_holiday(holiday, at:) = travel_to(at) { StudentHolidays::Change.new(holiday, by: lisa, now: at).call }

  # Lisa's bank approved the S$60 for 23 Dec, and Airwallex took it where it was only to hold it: it is staff's to settle
  # (LeftOverPayment) from the first run after she gave the week up, or once she takes it again.
  def taken_from_lisa_then_given_up(fake)
    add_chloe(lisa)
    fake.needs_action = true
    run_job(t("2026-12-17 10:00"))
    fake.needs_action = false
    travel_to(t("2026-12-17 10:01")) do
      place = week("2026-12-23").places.confirmed.sole
      fake.intent_becomes(Payments::ClassApproval.new(place, lisa, now: Time.current).start.fetch(:intent_id), "SUCCEEDED")
    end
    run_job(t("2026-12-17 10:05"))
    give_up(lisa, week("2026-12-23"), at: t("2026-12-17 10:10"))
  end

  test "money taken from Lisa too early is named when she took the place again and loses it: nobody reads that nothing was charged" do
    with_payments do |fake|
      taken_from_lisa_then_given_up(fake)
      add_chloe(lisa, to: week("2026-12-23"), at: t("2026-12-17 10:11"))
      place = week("2026-12-23").places.confirmed.sole
      place.card_payments.where(status: "held").update_all(status: "released")
      travel_to(t("2026-12-22 08:00")) { GroupClasses::PlaceLost.new(place, now: Time.current).call }
      told = Notification.where(kind: "class_place_lost")
      assert_equal [ nil, nil ], [ lisa, coach.user ].map { told.find_by!(user: _1).data["taken_cents"] }
      mail = Emails::UrgentClass.new(told.find_by!(user: lisa)).message.lines.join(" ")
      assert_includes mail, "The S$60 already taken from your card goes back to it."
      assert_not_includes mail, "Nothing was charged"
    end
  end

  test "money taken from Lisa too early: once she took the place again and gave it up again, her page doesn't say nothing was charged" do
    with_payments do |fake|
      taken_from_lisa_then_given_up(fake)
      add_chloe(lisa, to: week("2026-12-23"), at: t("2026-12-17 10:11"))
      give_up(lisa, week("2026-12-23"), at: t("2026-12-17 10:12"))
      line = -> { Student::PaymentLine.new(week("2026-12-23").places.find_by!(learner: chloe), lisa).call }
      assert_equal "The S$60 already taken from your card goes back to it", line.call
      LeftOverPayment.sole.update!(settled_at: Time.current)
      assert_nil line.call
    end
  end

  { "Tom" => -> { @tom }, "Lisa" => -> { lisa } }.each do |name, parent|
    test "money taken from Lisa too early doesn't cost #{name} the place when they take it after she gave it up" do
      user = instance_exec(&parent)
      with_payments do |fake|
        taken_from_lisa_then_given_up(fake)
        assert_equal :joined, add_chloe(user, to: week("2026-12-23"), at: t("2026-12-17 10:11")).status
        assert_includes holds, [ name, "23 Dec" ]
        [ "2026-12-17 10:15", "2026-12-22 08:00", "2026-12-22 19:00" ].each { run_job(t(_1)) }
        assert_equal name, payers["23 Dec"]
        assert_equal [ [ name, "23 Dec" ] ], holds
        # It was hers from before, so it goes back to her, once (M127).
        assert_equal [ 1, 0, [ [ lisa, 6000 ] ] ], [ fake.held.size, LeftOverPayment.open.count, CardRefund.all.map { [ _1.card_payment.payer, _1.amount_cents ] } ]
      end
    end
  end
end
