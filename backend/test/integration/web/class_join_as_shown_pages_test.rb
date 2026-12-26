require "test_helper"

# hicoach.app's page of a weekly class, left open while the coach changes its price or place: its forms join and wait at
# what the page showed, or do nothing and show what it is now. The forms are sent as the page has them. Sat 12 Dec 2026,
# 8:45 am; Daniel's Clinic is every Wednesday at 8:00 am from 16 Dec, S$60 each.
class WebClassJoinAsShownPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def path = "/g/#{@class.shared_code}"
  def alerts = css_select("[role=alert]").map { _1.text.squish }
  def rates(cents) = [ 1, 2 ].map { { students: _1, hourly_rate_cents: cents } }

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @class = GroupClasses::Create.new(coach, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
      capacity: 2, title: "Clinic", rates: rates(6000)
    ), now: Time.current).call
    post "/auth/password", params: { email: lisa.email, password: "correct-horse" }
  end

  def change(**params) = GroupClasses::ChangeTerms.new(@class, ActionController::Parameters.new(params), now: Time.current).call
  def fill = %i[marcus priya].each { GroupClasses::Join.new(@class, users(_1), now: Time.current, myself: true).call }

  # The page's own form for that action, as [address, what it sends].
  def form(action)
    form = css_select("form[action$='/#{action}']").first
    [ form["action"], form.css("input[type=hidden]").to_h { [ _1["name"], _1["value"] ] } ]
  end

  def press((address, sent), **more)
    post address, params: sent.merge(more.stringify_keys)
    follow_redirect! while response.redirect?
  end

  test "joining: the page says so, shows the new price and place with the same people ticked, and one more press joins" do
    get path
    old = form("join")
    change(rates: rates(9000), location_name: "Bishan Sports Hall")
    press(old, children: [ "Chloe" ])
    assert_equal [ "Something about this class has changed, so no place is booked yet. Check it and press again." ], alerts
    assert_includes css_select("main").text.squish,
                    "From Wed 30 Dec each student pays S$90. Until then each student pays S$60. From Wed 30 Dec the class is at Bishan Sports Hall."
    assert_equal [ "Chloe" ], css_select("form[action$='/join'] input[checked]").map { _1["value"] }
    assert_empty @class.places

    now = form("join")
    press(now, children: [ "Chloe" ])
    assert_empty alerts
    assert_equal [ "Chloe" ], @class.places.confirmed.map { _1.learner.name }

    # The same press again, with the class changed once more.
    change(rates: rates(9500))
    press(now, children: [ "Chloe" ])
    assert_empty alerts
    assert_equal 1, @class.places.count
  end

  test "a page opened before pages said what they showed joins as before" do
    get path
    address, sent = form("join")
    change(rates: rates(5000))
    press([ address, sent.except("shown") ], myself: "1")
    assert_empty alerts
    assert_equal 1, @class.joined
  end

  test "waiting, and changing to 'Join automatically'" do
    fill
    get path
    old = form("wait")
    change(rates: rates(5000))
    GroupClassWait::WAYS.each do |way|
      press(old, way: way, myself: "1")
      assert_equal [ "Something about this class has changed, so nobody is added to the waiting list yet. Check it and press again." ], alerts
    end
    assert_empty GroupClassWait.all

    now = form("wait")
    press(now, way: "tell", myself: "1")
    assert_equal [ "tell" ], GroupClassWait.pluck(:way)
    old = form("wait_way")
    change(rates: rates(4000))
    press(now, way: "tell", myself: "1")
    assert_empty alerts

    press(old)
    assert_equal [ "Something about this class has changed, so your choice for the waiting list isn't changed yet. Check it and press again." ], alerts
    assert_equal [ "tell" ], GroupClassWait.pluck(:way)
    now = form("wait_way")
    2.times { press(now) }
    assert_empty alerts
    assert_equal [ "automatic" ], GroupClassWait.pluck(:way)
  end
end
