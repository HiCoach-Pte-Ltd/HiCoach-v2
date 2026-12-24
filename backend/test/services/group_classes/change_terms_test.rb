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
    GroupClasses::ChangeTerms.new(@first.reload, ActionController::Parameters.new(params), now: at).call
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

    GroupClasses::ExtendWeekly.new(@series, now: t("2026-12-28 08:00")).call
    assert_equal [ 6000, 6000, 7000, 7000, 7000, 7000 ], prices
    assert_equal [ nil, { "1" => 7000, "2" => 5000 } ], @series.reload.values_at(:next_on, :rates)
  end

  test "a day sooner than 14 days away is refused, a later one is kept" do
    refused = assert_raises(Requests::Refused) { change(rates: rates(7000, 5000), starts_on: "2026-12-26") }
    assert_equal "rise_date", refused.code
    change(rates: rates(7000, 5000), starts_on: "2027-01-02")
    assert_equal [ 6000, 6000, 6000, 7000 ], prices
  end

  test "a lower price is for the next class nobody's money is held for" do
    place = @first.places.first
    CardPayment.create!(group_class_place: place, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 6000, status: "held")

    change(rates: rates(4000, 4000))

    assert_equal [ 6000, 4000, 4000, 4000 ], prices
    assert_equal [ "From Wed 23 Dec each student pays S$40. Until then each student pays S$60 with 1 in the class or S$50 with 2." ], lines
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

  test "today's price again calls the planned change off, and everyone is told" do
    change(rates: rates(7000, 5000))
    change(rates: rates(6000, 5000))

    assert_equal [ 6000 ] * 4, prices
    assert_equal [ "The change from Wed 30 Dec we told you about is off.", "Nothing changes: the price and the place stay as they are." ], lines
    assert_no_difference(-> { told.count }) { change(rates: rates(6000, 5000)) }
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

  test "a one-off class can't be changed like that" do
    @first.update!(group_class_series: nil)
    assert_equal "class_over", assert_raises(Requests::Refused) { change(rates: rates(7000, 5000)) }.code
  end
end
