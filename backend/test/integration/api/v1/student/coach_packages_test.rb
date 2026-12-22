require "test_helper"

# Buying a package from a coach's booking screen in the app (spec, "Buying a package from the coach's booking
# page"; Joshua, 21 Dec 2026): the same service and sentences as hicoach.app/daniel-reyes/packages. Sat 12 Dec
# 2026, 8:45 am. Daniel teaches tennis at S$80 an hour and offers 10 hours for S$955 and 5 hours at 15% off.
class StudentCoachPackagesTest < ActionDispatch::IntegrationTest
  BOOKING = "/api/v1/student/coaches/daniel-reyes/booking".freeze
  LIST = "/api/v1/student/coaches/daniel-reyes/packages".freeze

  def coach = coach_profiles(:daniel)
  def tennis = sports(:tennis)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def links = PackageLink.where(coach_profile: coach)

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def stop(user) = BookingStop.create!(user: user, stopped_by: user, reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: tennis, hours: 10, price_cents: 95_500)
    @deal = Package.create!(coach_profile: coach, sport: tennis, hours: 5, price_cents: 34_000, discount_percent: 15)
    @headers = auth(:lisa)
  end

  test "the booking screen carries Buy a package only while the login could buy one" do
    get BOOKING, headers: @headers
    assert_equal({ "label" => "Buy a package", "api_path" => LIST }, body["packages"])
    assert_equal [ "open", "Ask Daniel" ], body.values_at("state", "button"), "booking stays as it was"

    stop(lisa)
    get BOOKING, headers: @headers
    assert_equal [ "stopped", nil ], body.values_at("state", "packages")
    BookingStop.where(user: lisa).update_all(lifted_at: Time.current)

    Package.update_all(status: "paused")
    get BOOKING, headers: @headers
    assert_nil body["packages"]
  end

  test "the list is hicoach.app's: each package on offer in the link page's words, with what to post to pick it" do
    Package.create!(coach_profile: coach, sport: tennis, hours: 20, price_cents: 150_000, status: "paused")
    get LIST, headers: @headers
    assert_response :ok
    assert_matches_example "student_coach_packages.json", body
    assert_equal [ "open", "Buy a package", PackageLinks::Offered::OPEN_LINE, nil ], body.values_at("state", "title", "line", "book_button")
    assert_equal [ "daniel-reyes", "Daniel Reyes", "Daniel" ], body["coach"].values_at("slug", "name", "first_name")

    five, ten = body["packages"]
    assert_equal 2, body["packages"].size
    assert_equal [ @deal.id, "5 hours of tennis", "Buy 5 hours of tennis", "#{LIST}/#{@deal.id}/pick" ], five.values_at("id", "title", "button", "api_path")
    assert_equal({ "was" => "S$400", "now" => "S$340", "badge" => "15% off", "an_hour" => "S$68 an hour",
                   "line" => "You save S$60 on Daniel's S$80 hourly rate." }, five["deal"])
    assert_equal [ [ "Use it by", "11 Dec 2027" ] ], five["rows"].map { _1.values_at("label", "value") }
    assert_equal [ "10 hours of tennis", nil ], ten.values_at("title", "deal")
    assert_equal [ [ "Price", "S$955 · S$95.50 an hour" ], [ "Use it by", "11 Dec 2027" ] ], ten["rows"].map { _1.values_at("label", "value") }
  end

  test "picking a package answers the code of a link of Lisa's own, which the package screen opens and buys through" do
    post "#{LIST}/#{@package.id}/pick", headers: @headers, as: :json
    assert_response :ok
    link = links.sole
    assert_equal({ "code" => link.display_code }, body)
    assert_equal [ lisa, @package, true ], [ link.payer, link.package, link.from_booking_page ]
    assert_empty PackagePurchase.all

    # Picked again: the same link.
    post "#{LIST}/#{@package.id}/pick", headers: @headers, as: :json
    assert_equal link.display_code, body["code"]
    assert_equal 1, links.count

    # The app's package screen reads it and buys it as a link Daniel sent.
    get "/api/v1/student/package_links/#{link.display_code}", headers: @headers
    assert_response :ok
    assert_equal [ "open", "10 hours of tennis with Daniel Reyes", "Get this package" ],
                 [ body["state"], body["title"], body.dig("buy", "button") ]

    post "/api/v1/student/package_links/#{link.display_code}/buy", headers: @headers, as: :json
    assert_response :ok
    assert_equal "Daniel has been told. You now have 10 h of tennis credit, expires 11 Dec 2027. Another 3 h is kept for your coming lessons.", body["notice"]
    purchase = PackagePurchase.sole
    assert_equal [ link, lisa, "paid", 10, 95_500 ], [ purchase.package_link, purchase.payer, purchase.status, purchase.hours, purchase.price_cents ]
    assert_equal [ 600, Date.new(2027, 12, 11) ], CreditBatch.where(payer: lisa, coach_profile: coach).sole.then { [ _1.minutes, _1.expires_on ] }
  end

  test "a package that can't be picked is refused in the service's words, and nothing is made" do
    @package.update!(status: "paused")
    post "#{LIST}/#{@package.id}/pick", headers: @headers, as: :json
    assert_response :conflict
    assert_equal [ "package_not_offered", "That package isn't on offer any more." ], error

    post "#{LIST}/#{SecureRandom.uuid}/pick", headers: @headers, as: :json
    assert_equal "package_not_offered", error.first

    stop(lisa)
    post "#{LIST}/#{@deal.id}/pick", headers: @headers, as: :json
    assert_response :conflict
    assert_equal [ "account_stopped", Copy.refusal("account_stopped") ], error
    assert_empty links
  end

  test "a stopped login, and a coach with nothing on offer, get a line in place of the packages" do
    stop(lisa)
    get LIST, headers: @headers
    assert_equal [ "stopped", Copy.refusal("account_stopped"), [], nil ], body.values_at("state", "line", "packages", "book_button")
    assert_equal({ "label" => "Message HiCoach", "url" => "https://wa.me/6597375966" }, body["help"])
    BookingStop.where(user: lisa).update_all(lifted_at: Time.current)

    Package.update_all(status: "paused")
    get LIST, headers: @headers
    assert_response :ok
    assert_equal [ "none", "Daniel has no packages on offer right now.", [], "Book a lesson with Daniel" ],
                 body.values_at("state", "line", "packages", "book_button")
  end

  test "the coach's own, an unknown coach and a switched-off coach are not found; signing in is needed" do
    get LIST
    assert_response :unauthorized

    get LIST, headers: auth(:daniel)
    assert_response :not_found
    get "/api/v1/student/coaches/nobody-here/packages", headers: @headers
    assert_response :not_found
    assert_equal "That coach's page isn't open.", response.parsed_body.dig("error", "message")

    users(:daniel).update_columns(switched_off_at: Time.current)
    get LIST, headers: @headers
    assert_response :not_found
    post "#{LIST}/#{@package.id}/pick", headers: @headers, as: :json
    assert_response :not_found
    assert_empty links
  end
end
