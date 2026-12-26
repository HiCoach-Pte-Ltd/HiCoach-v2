require "test_helper"

# Counting who opens a coach's booking page (BookingPageView).
class WebBookingPageViewsTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  PHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) Safari/604.1".freeze

  def coach = coach_profiles(:daniel)
  def open_page(agent: PHONE) = get(PAGE, headers: { "User-Agent" => agent })
  def visitors = coach.booking_page_views.pluck(:visitor)

  test "each opening counts, and the same browser is the same person" do
    2.times { open_page }
    assert_equal [ 2, 1 ], [ visitors.size, visitors.uniq.size ]
    reset!
    open_page
    assert_equal [ 3, 2 ], [ visitors.size, visitors.uniq.size ]
  end

  test "looking at another length on the page isn't another opening" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    get "#{PAGE}/times?length=30", headers: { "User-Agent" => PHONE }
    assert_response :ok
    assert_empty visitors
  end

  test "coming back after a refused booking, or from the custom time, isn't another opening" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    travel_to(t("2026-12-12 08:45")) do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: PAGE }
      open_page
      post "#{PAGE}/book", headers: { "User-Agent" => PHONE }
      get response.location, headers: { "User-Agent" => PHONE }
      assert_select "[role=alert]", "Pick at least one time."
      get PAGE, params: { day: "2026-12-18", starts: "06:00", minutes: "75" }, headers: { "User-Agent" => PHONE }
      assert_response :ok
    end
    assert_equal 1, visitors.size
  end

  test "a visitor number that was tampered with is replaced" do
    cookies[:visitor] = "daniel"
    open_page
    assert_match(/\A\h{8}-/, visitors.sole)
  end

  test "the coach's own visits and programs that read the link aren't counted" do
    [ "WhatsApp/2.23.20.0", "facebookexternalhit/1.1", "Googlebot/2.1", "" ].each { |agent| open_page(agent: agent) }
    head PAGE, headers: { "User-Agent" => PHONE }
    assert_empty visitors
    post "/auth/password", params: { email: coach.user.email, password: "correct-horse", return_to: PAGE }
    open_page
    assert_response :ok
    assert_empty visitors
  end
end
