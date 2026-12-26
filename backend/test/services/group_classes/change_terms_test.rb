require "test_helper"

# A weekly class gets another price or place (GroupClasses::ChangeTerms, M222).
class GroupClasses::ChangeTermsTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 2, title: "Clinic", rates: rates(6000, 5000) }
    @first = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    @series = @first.group_class_series
    @series.members.create!(learner: learners(:chloe), payer: users(:lisa))
    @series.group_classes.each { _1.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed") }
  end

  def rates(one, two) = [ { students: 1, hourly_rate_cents: one }, { students: 2, hourly_rate_cents: two } ]

  def change(at: now, **params)
    week = @first.reload.group_class_series&.group_classes&.where("starts_at > ?", at)&.order(:starts_at)&.first
    GroupClasses::ChangeTerms.new(week || @first, ActionController::Parameters.new(params), now: at).call
  end

  def prices = @series.group_classes.order(:starts_at).map { GroupClasses::Price.cents(_1.reload, 1) }
  def places = @series.group_classes.order(:starts_at).map { _1.reload.location_name }
  def told = Notification.where(kind: "class_terms_changed").order(:created_at)
  def lines = told.last.data["lines"]

  test "a higher price starts with the first class 14 days or more after everyone is told, and later weeks have it" do
    change(rates: rates(7000, 5000))

    # 16, 23, 30 Dec and 6 Jan; the earliest day is Sun 27 Dec.
    assert_equal [ 6000, 6000, 7000, 7000 ], prices
    assert_equal [ [ users(:lisa), [ "From Wed 30 Dec each student pays S$70 with 1 in the class or S$50 with 2. " \
                                     "Until then each student pays S$60 with 1 in the class or S$50 with 2." ] ] ],
                 told.map { [ _1.user, _1.data["lines"] ] }

    GroupClasses::ExtendWeekly.new(@series, now: t("2026-12-30 07:00")).call
    assert_equal [ 6000, 6000, 7000, 7000, 7000, 7000 ], prices
    assert_equal [ nil, { "1" => 7000, "2" => 5000 } ], @series.reload.values_at(:next_on, :rates)
  end

  test "a day sooner than 14 days away, or one that is no date, is refused, a later one is kept" do
    [ "2026-12-26", "9" * 200 ].each do |day|
      refused = assert_raises(Requests::Refused) { change(rates: rates(7000, 5000), starts_on: day) }
      assert_equal "rise_date", refused.code
    end
    change(rates: rates(7000, 5000), starts_on: "2027-01-02")
    assert_equal [ 6000, 6000, 6000, 7000 ], prices
  end

  # 13 Jan isn't made yet, and Daniel is away then. He takes the holiday back later.
  test "a change starts with the first class there is, and a week that comes back before it is as everyone was told" do
    away = CoachHoliday.create!(coach_profile: coach, starts_on: "2027-01-11", ends_on: "2027-01-15")
    asked = { rates: rates(7000, 7000), location_name: "Bishan Sports Hall", starts_on: "2027-01-08" }
    change(**asked)
    assert_equal [ "From Wed 20 Jan each student pays S$70. Until then each student pays S$60 with 1 in the class or S$50 with 2. " \
                   "From Wed 20 Jan the class is at Bishan Sports Hall. Until then it's at Kallang Tennis Centre." ], lines
    assert_no_difference(-> { told.count }) { change(**asked) }

    away.destroy!
    GroupClasses::ExtendWeekly.new(@series.reload, now: t("2026-12-28 08:00")).call
    assert_equal [ 6000, 6000, 6000, 6000, 6000, 7000 ], prices
    assert_equal [ "Kallang Tennis Centre" ] * 5 + [ "Bishan Sports Hall" ], places
  end

  test "a week that was cancelled, or whose time was taken, isn't the day a change starts" do
    third, fourth = @series.group_classes.order(:starts_at).last(2)
    third.destroy!
    change(rates: rates(7000, 7000))
    assert_match(/\AFrom Wed 6 Jan /, lines.sole)

    fourth.update!(status: "cancelled", cancelled_reason: "coach", cancelled_at: now)
    change(rates: rates(8000, 8000))
    assert_match(/ From Wed 13 Jan each student pays S\$80\. /, lines.join(" "))
  end

  test "a change is refused when the coach is away for every class left" do
    @series.update!(ends_on: "2027-01-06")
    @series.group_classes.order(:starts_at).last(2).each { _1.update!(status: "cancelled", cancelled_reason: "holiday", cancelled_at: now) }
    assert_equal("class_change_too_late", assert_raises(Requests::Refused) { change(rates: rates(7000, 7000)) }.code)
  end

  test "a change can start with the last class" do
    @series.update!(ends_on: "2026-12-30")
    change(rates: rates(7000, 5000))
    assert_equal [ Date.new(2026, 12, 30), Date.new(2026, 12, 30) ], [ @series.reload.next_on, @series.last_class_on ]
  end

  test "a lower price is for the next class nobody's money is held for" do
    place = @first.places.first
    CardPayment.create!(group_class_place: place, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 6000, status: "held")

    change(rates: rates(4000, 4000))

    assert_equal [ 6000, 4000, 4000, 4000 ], prices
    assert_equal [ "From Wed 23 Dec each student pays S$40. Until then each student pays S$60 with 1 in the class or S$50 with 2." ], lines
  end

  # The class on 30 Dec costs S$70 by the plan, and its money is held on 24 Dec.
  def plan_and_hold
    change(rates: rates(7000, 7000))
    third = @series.group_classes.order(:starts_at).third
    CardPayment.create!(group_class_place: third.places.first, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 7000, status: "held")
    third
  end

  HELD = "But on Wed 30 Dec each student pays S$70, the price it had when money was held for it.".freeze

  test "a planned price called off after money was held at it: that class keeps it, and everyone reads so" do
    third = plan_and_hold
    later = t("2026-12-25 09:00")
    change(at: later, rates: rates(6000, 5000))

    assert_equal [ 6000, 6000, 7000, 6000 ], prices
    assert_equal [ "The change from Wed 30 Dec we told you about is off.", "Nothing changes: the price and the place stay as they are.", HELD ], lines
    page = ->(week) { GroupClasses::Page.new(week.reload, users(:lisa), now: later).change_line }
    assert_equal "This price is for Wed 30 Dec only: it is the one it had when money was held for it. " \
                 "On other Wednesdays each student pays S$60 with 1 in the class or S$50 with 2.", page.(third)
    alone = HELD.delete_prefix("But ").upcase_first
    assert_equal alone, page.(@series.group_classes.order(:starts_at).last)
    assert_equal alone, GroupClasses::Details.call(third, now: later)[:change_terms][:line]
    assert_nil GroupClasses::Page.new(third, users(:lisa), now: t("2026-12-31 09:00")).change_line&.then { _1[HELD] }
  end

  test "a change called off with nothing left of it doesn't ask whether it suits them" do
    change(location_name: "Bishan Sports Hall", starts_on: "2026-12-30")
    assert_match(/doesn't suit you/, Emails::Urgent.message(told.last).lines.join(" "))
    change(location_name: "Kallang Tennis Centre")
    assert_equal "Nothing changes: the price and the place stay as they are.", Emails::Urgent.message(told.last).lines.last
  end

  test "another court called off after money was held: that class keeps the court, and everyone reads so" do
    change(location_name: "Kallang Tennis Centre", location_detail: "Court 3", starts_on: "2026-12-30")
    third = @series.group_classes.order(:starts_at).third
    CardPayment.create!(group_class_place: third.places.first, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 6000, status: "held")
    change(at: t("2026-12-29 09:00"), location_name: "Kallang Tennis Centre")
    assert_equal "Court 3", third.reload.location_detail
    assert_equal "But on Wed 30 Dec the class is at Kallang Tennis Centre · Court 3, the place it had when money was held for it.", lines.last
  end

  # It moves to Bishan from 30 Dec by the plan. Calling that off on 29 Dec would move it back after the class can be left free.
  test "a planned place called off or replaced after money was held: that class keeps its place, and everyone reads so" do
    change(location_name: "Bishan Sports Hall", starts_on: "2026-12-30")
    third = @series.group_classes.order(:starts_at).third
    CardPayment.create!(group_class_place: third.places.first, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 6000, status: "held")
    later = t("2026-12-29 09:00")
    kept = "on Wed 30 Dec the class is at Bishan Sports Hall, the place it had when money was held for it."
    kallang, bishan = "Kallang Tennis Centre", "Bishan Sports Hall"
    change(at: later, location_name: kallang)
    assert_equal [ kallang, kallang, bishan, kallang ], places
    assert_equal [ "The change from Wed 30 Dec we told you about is off.", "Nothing changes: the price and the place stay as they are.", "But #{kept}" ], lines
    assert_equal "Clinic with Daniel: the change is off", Emails::Urgent.message(told.last).subject
    assert_match(/doesn't suit you/, Emails::Urgent.message(told.last).lines.join(" "), "one week isn't as they knew it")
    page = ->(week) { GroupClasses::Page.new(week.reload, users(:lisa), now: later).change_line }
    assert_equal "This place is for Wed 30 Dec only: it is the one it had when money was held for it. On other Wednesdays the class is at #{kallang}.", page.(third)
    assert_equal kept.upcase_first, page.(@series.group_classes.order(:starts_at).last)
    assert_equal kept.upcase_first, GroupClasses::Details.call(third, now: later)[:change_terms][:line]

    change(at: later, location_name: "Yio Chu Kang", rates: rates(7000, 7000))
    assert_equal [ kallang, kallang, bishan, kallang ], places
    assert_equal "But #{kept}", lines.last
    assert_equal "Clinic with Daniel changes", Emails::Urgent.message(told.last).subject
  end

  test "a planned price and place called off after money was held: one sentence says both for that class" do
    change(location_name: "Bishan Sports Hall", rates: rates(7000, 7000), starts_on: "2026-12-30")
    third = @series.group_classes.order(:starts_at).third
    CardPayment.create!(group_class_place: third.places.first, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 7000, status: "held")
    change(at: t("2026-12-29 09:00"), location_name: "Kallang Tennis Centre", rates: rates(6000, 5000))
    assert_equal "But on Wed 30 Dec each student pays S$70 and the class is at Bishan Sports Hall, as when money was held for it.", lines.last
  end

  test "a planned price replaced after money was held at it: that class keeps it, and everyone reads so" do
    third = plan_and_hold
    later = t("2026-12-25 09:00")
    change(at: later, rates: rates(7500, 7500))

    assert_equal [ 6000, 6000, 7000, 6000 ], prices
    planned = "From Wed 13 Jan each student pays S$75. Until then each student pays S$60 with 1 in the class or S$50 with 2."
    assert_equal [ "The change from Wed 30 Dec we told you about is off.", planned, HELD ], lines
    assert_equal "This price is for Wed 30 Dec only: it is the one it had when money was held for it. #{planned}",
                 GroupClasses::Page.new(third.reload, users(:lisa), now: later).change_line
  end

  test "a lower price after money was held at a planned one: that class keeps it, and everyone reads so" do
    plan_and_hold
    change(at: t("2026-12-25 09:00"), rates: rates(4000, 4000))

    assert_equal [ 6000, 6000, 7000, 4000 ], prices
    assert_equal [ "The change from Wed 30 Dec we told you about is off.",
                   "From Wed 6 Jan each student pays S$40. Until then each student pays S$60 with 1 in the class or S$50 with 2.", HELD ], lines
  end

  test "the same change saved again later, for the same class or the earliest day, changes nothing and tells nobody" do
    change(rates: rates(7000, 5000), starts_on: "2026-12-27")
    assert_no_difference(-> { told.count }) do
      change(at: t("2026-12-14 09:00"), rates: rates(7000, 5000), starts_on: "2026-12-29")
      change(at: t("2026-12-14 09:00"), rates: rates(7000, 5000), starts_on: "2026-12-27")
      change(at: t("2026-12-18 09:00"), rates: rates(7000, 5000), starts_on: "2027-01-02")
    end
    assert_equal [ 6000, 6000, 7000, 7000 ], prices
    change(at: t("2026-12-18 09:00"), rates: rates(7000, 5000), starts_on: "2027-01-05")
    assert_equal [ 6000, 6000, 6000, 7000 ], prices
  end

  test "a weekly class that hasn't begun names no time before its first class" do
    params = { starts_at: "2027-02-10T10:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 2, title: "Spring", rates: rates(6000, 6000) }
    @first = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    @first.group_class_series.members.create!(learner: learners(:chloe), payer: users(:lisa))
    change(rates: rates(7000, 7000), location_name: "Bishan Sports Hall")
    assert_equal [ "From Wed 10 Feb each student pays S$70. From Wed 10 Feb the class is at Bishan Sports Hall." ], lines
    assert_equal 7000, GroupClasses::Price.cents(@first.reload, 1)
  end

  test "someone who leaves after a paid month is told when they are still there for a changed class, and not after" do
    member = @series.members.sole
    member.update!(leaves_on: Date.new(2027, 1, 31))
    @series.group_classes.each { |week| week.places.delete_all }
    change(location_name: "Bishan Sports Hall")
    assert_equal [ users(:lisa) ], told.map(&:user)

    member.update!(leaves_on: Date.new(2026, 12, 29))
    assert_no_difference(-> { told.count }) { change(location_name: "Yio Chu Kang") }
  end

  test "another place starts 14 days or more later, and the price stays" do
    change(location_name: "Bishan Sports Hall")

    assert_equal [ "Kallang Tennis Centre" ] * 2 + [ "Bishan Sports Hall" ] * 2, places
    assert_equal [ 6000 ] * 4, prices
    assert_equal [ "From Wed 30 Dec the class is at Bishan Sports Hall. Until then it's at Kallang Tennis Centre." ], lines
  end

  test "someone who comes to one later week alone is told too, and nobody twice" do
    @series.group_classes.order(:starts_at).last.places.create!(learner: learners(:marcus), payer: users(:marcus), status: "confirmed")
    2.times { change(rates: rates(7000, 5000)) }
    assert_equal [ users(:lisa), users(:marcus) ].sort_by(&:id), told.map(&:user).sort_by(&:id)
  end

  # What Chloe's other parent, who doesn't pay, reads: the title and the text.
  def told_tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: []).tap { GuardianLink.create!(parent: _1, learner: learners(:chloe)) }
    before = Notification.where(user: @tom).ids
    yield
    Notification.where(user: @tom).where.not(id: before).order(:created_at).map { Push::Words.for(_1).then { |said| [ said.title, said.body ] } }
  end

  test "a child's other parent is told of another place once, without the price, and when it is off" do
    has = "Chloe has a place in Clinic with Daniel."
    from = "From Wed 30 Dec the class is at Bishan Sports Hall. Until then it's at Kallang Tennis Centre."
    moves = -> { change(location_name: "Bishan Sports Hall", rates: rates(7000, 5000)) }
    assert_equal [ [ "New place for Chloe's class", "#{has} #{from}" ] ], told_tom(&moves)
    assert_empty told_tom(&moves)
    assert_equal "/my/classes/#{@first.id}", Push::Words.for(Notification.where(user: @tom).sole).address

    # The price alone changes a day later, up, down and back, and then the place is off.
    day_later = t("2026-12-13 09:00")
    [ 7500, 4000, 6000 ].each { |price| assert_empty(told_tom { change(at: day_later, location_name: "Bishan Sports Hall", rates: rates(price, 4000)) }) }
    assert_equal [ [ "Chloe's class: the change is off",
                     "#{has} The change from Wed 30 Dec we told you about is off. The place stays as it is." ] ],
                 told_tom { change(location_name: "Kallang Tennis Centre") }
  end

  test "another court at the same place is named" do
    change(location_name: "Kallang Tennis Centre", location_detail: "Court 3")
    assert_equal [ "From Wed 30 Dec the class is at Kallang Tennis Centre · Court 3. Until then it's at Kallang Tennis Centre." ], lines
  end

  test "whoever has no place in the class reads where it moves without the court or meeting point" do
    GroupClassSeries.where(id: @series.id).update_all(location_detail: "Meet at Block 12")
    GroupClass.where(group_class_series_id: @series.id).update_all(location_detail: "Meet at Block 12")
    line = ->(user, week = @first) { GroupClasses::Page.new(week.reload, user, now: now).change_line }
    third = @series.group_classes.order(:starts_at).third
    CardPayment.create!(group_class_place: third.places.first, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 6000, status: "held")

    change(location_name: "Kallang Tennis Centre", location_detail: "Court 3", starts_on: "2027-01-06")
    assert_match "Court 3. Until then it's at Kallang Tennis Centre · Meet at Block 12.", line.(users(:lisa))
    [ nil, users(:marcus) ].each { assert_nil line.(_1) }

    change(location_name: "Bishan Sports Hall", location_detail: "Court 5")
    last = @series.group_classes.order(:starts_at).last
    kept = "Wed 30 Dec the class is at Kallang Tennis Centre"
    assert_match "#{kept} · Meet at Block 12, the place", line.(users(:lisa), last)
    [ nil, users(:marcus) ].each do |user|
      assert_match "#{kept}, the place it had when money was held for it.", line.(user, last)
      assert_no_match(/Block 12|Court/, @series.group_classes.map { line.(user, _1) }.join(" "))
    end
  end

  test "a child's other parent hears nothing of a price, and reads which class keeps its place" do
    assert_empty(told_tom { change(rates: rates(7000, 5000)) })
    assert_empty(told_tom { change(rates: rates(4000, 4000)) })
    change(location_name: "Bishan Sports Hall", starts_on: "2026-12-30")
    third = @series.group_classes.order(:starts_at).third
    CardPayment.create!(group_class_place: third.places.first, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 4000, status: "held")
    said = told_tom { change(at: t("2026-12-29 09:00"), location_name: "Kallang Tennis Centre") }.sole.last
    assert said.end_with?("The place stays as it is. But on Wed 30 Dec the class is at Bishan Sports Hall, the place it had when money was held for it."), said
  end

  test "another place and a lower price at once: a child who comes only to a week before the move, nothing for the other parent" do
    @series.members.delete_all
    @series.group_classes.order(:starts_at).drop(1).each { |week| week.places.delete_all }
    assert_empty(told_tom { change(location_name: "Bishan Sports Hall", rates: rates(4000, 4000)) })
    assert_equal [ users(:lisa) ], told.map(&:user)
  end

  test "today's price again calls the planned change off, and everyone is told" do
    change(rates: rates(7000, 5000))
    change(rates: rates(6000, 5000))

    assert_equal [ 6000 ] * 4, prices
    assert_equal [ "The change from Wed 30 Dec we told you about is off.", "Nothing changes: the price and the place stay as they are." ], lines
    assert_no_difference(-> { told.count }) { change(rates: rates(6000, 5000)) }
  end

  test "from an old screen, only what the coach changed on it changes" do
    change(rates: rates(7000, 5000), starts_on: "2027-01-02")
    # The other phone's screen was read before that: it still says S$60 and Sun 27 Dec, and the coach changes only the place.
    change(rates: [], location_name: "Bishan Sports Hall", starts_on: "2026-12-27", changed: %w[place])
    assert_equal [ [ 6000, 6000, 6000, 7000 ], [ "Kallang Tennis Centre" ] * 3 + [ "Bishan Sports Hall" ] ], [ prices, places ]

    # One class size, with another day picked. The other size and the place stay.
    change(rates: [ { students: 2, hourly_rate_cents: 5500 } ], starts_on: "2026-12-27", changed: %w[rates starts_on])
    assert_equal [ { "1" => 7000, "2" => 5500 }, "Bishan Sports Hall", Date.new(2026, 12, 30) ],
                 @series.reload.values_at(:next_rates, :next_location_name, :next_on)
    assert_no_difference(-> { told.count }) { change(starts_on: "2026-12-27", changed: []) }

    # Today's price again calls off the price alone.
    change(rates: rates(6000, 5000), changed: %w[rates])
    assert_equal [ nil, "Bishan Sports Hall" ], @series.reload.values_at(:next_rates, :next_location_name)
  end

  test "an old screen doesn't put back a price lowered on the other phone" do
    change(rates: rates(4000, 4000))
    change(rates: [], location_name: "Bishan Sports Hall", starts_on: "2026-12-27", changed: %w[place])
    assert_equal [ 4000 ] * 4, prices
  end

  test "leaving before the new price starts is free" do
    give_card(users(:lisa))
    change(rates: rates(7000, 5000))
    dearer = @series.group_classes.order(:starts_at).third.places.first
    with_payments { assert_nil GroupClasses::LateCancel.cost_cents(dearer, now: t("2026-12-28 23:00")) }
  end

  test "everyone who comes is emailed, and the class's page says what is to come" do
    change(rates: rates(7000, 5000))
    mail = Emails::Urgent.message(told.last)
    assert_equal "Clinic with Daniel changes", mail.subject
    assert_match "cancel the entire series", mail.lines.last
    assert_match "From Wed 30 Dec each student pays S$70", GroupClasses::Page.new(@first.reload, users(:lisa), now: now).change_line
  end

  test "an email that waited isn't sent once the change is off or planned anew" do
    settled = -> { told.map { |notice| Emails::Urgent.settled?(notice, now) } }
    travel_to(now) { change(rates: rates(7000, 5000)) }
    travel_to(now + 1.hour) { change(location_name: "Bishan Sports Hall", changed: %w[place]) }
    assert_equal [ true, false ], settled.call
    travel_to(now + 2.hours) { change(rates: rates(6000, 5000), location_name: "Kallang Tennis Centre") }
    assert_equal [ true, true, false ], settled.call
  end

  test "a one-off class can't be changed like that" do
    @first.update!(group_class_series: nil)
    assert_equal "class_over", assert_raises(Requests::Refused) { change(rates: rates(7000, 5000)) }.code
  end
end
