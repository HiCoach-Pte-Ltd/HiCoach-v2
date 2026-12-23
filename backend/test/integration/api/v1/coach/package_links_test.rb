require "test_helper"

# Sending a package as a link (slice 5, piece C; spec, "Payment links"). Daniel offers 10 hours of
# tennis for S$750; Lisa pays for Chloe and is one of his students.
class CoachPackageLinksApiTest < ActionDispatch::IntegrationTest
  def body = response.parsed_body
  def error_code = body.dig("error", "code")
  def refusal = [ response.status, error_code ]
  def lisa = users(:lisa)

  setup do
    @daniel = coach_profiles(:daniel)
    CoachSport.create!(coach_profile: @daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: @daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    @package = Package.create!(coach_profile: @daniel, sport: sports(:tennis), hours: 10, price_cents: 75_000)
    travel_to t("2026-12-12 08:45")
  end

  def send_link(fixture = :daniel, **params)
    post "/api/v1/coach/package_links", params: { package_id: @package.id }.merge(params), headers: auth(fixture), as: :json
  end

  def chloe = { learner_id: learners(:chloe).id, payer_id: lisa.id }

  def listed
    get "/api/v1/coach/packages", headers: auth(:daniel)
    assert_response :ok
    body["links"]
  end

  test "a link for one of the coach's students: its address, the message to send, and only that login can buy" do
    send_link(student: chloe)
    assert_response :created
    assert_matches_example "coach_package_link.json", body
    link = PackageLink.sole
    assert_equal [ @package, lisa, learners(:chloe), nil ], [ link.package, link.payer, link.learner, link.claimed_by ]

    shown = body["link"]
    assert_equal [ link.id, @package.id, "10 hours of tennis", "Lisa Moh, for Chloe", "waiting", "Sent Sat 12 Dec · not bought yet" ],
                 shown.values_at("id", "package_id", "title", "student", "status", "line")
    share = shown["share"]
    assert_match %r{\Ahttps?://.+/p/[0-9A-Z]{5}-[0-9A-Z]{5}\z}, share["url"]
    assert_equal [ link.display_code, "10 hours of tennis with Daniel Reyes" ], share.values_at("code", "heading")
    assert_equal "Hi Lisa, here's my package of 10 hours of tennis. See the price and buy it here: #{share['shown']}", share["message"]
  end

  test "a link for a student with their own login is listed by their name alone" do
    CoachStudent.create!(coach_profile: @daniel, payer: users(:marcus), learner: learners(:marcus), joined_on: Date.new(2026, 9, 1))
    send_link(student: { learner_id: learners(:marcus).id, payer_id: users(:marcus).id })
    assert_equal "Marcus Tan", body.dig("link", "student")
  end

  test "a link for a new student greets nobody by name and is listed as New student" do
    send_link(student: { new: true })
    assert_response :created
    assert_equal [ nil, nil ], PackageLink.sole.attributes.values_at("payer_id", "learner_id")
    assert_equal "New student", body.dig("link", "student")
    assert body.dig("link", "share", "message").start_with?("Hi, here's my package of 10 hours of tennis.")
  end

  test "the package must be the coach's and on offer, and the student one of theirs" do
    send_link(student: { learner_id: learners(:sarah_koh).id, payer_id: users(:sarah_koh).id })
    assert_equal [ 422, "link_student" ], refusal
    send_link
    assert_equal [ 422, "link_student" ], refusal

    @package.update!(status: "paused")
    send_link(student: chloe)
    assert_equal [ 409, "package_paused" ], refusal
    @package.update!(status: "deleted")
    send_link(student: chloe)
    assert_equal [ 404, "not_found" ], refusal
    @package.update!(status: "active")

    send_link(:other_coach, student: { new: true })
    assert_equal [ 404, "not_found" ], refusal
    send_link(package_id: "not-a-package", student: { new: true })
    assert_equal [ 404, "not_found" ], refusal
    send_link(:lisa, student: { new: true })
    assert_response :forbidden
    assert_equal 0, PackageLink.count
  end

  test "the links sent are listed with the packages: waiting first, then bought, and a paused package's links say so" do
    send_link(student: chloe)
    travel_to t("2026-12-12 09:00")
    send_link(student: { new: true })
    bought = PackageLink.find_by!(payer: lisa)
    travel_to t("2026-12-13 10:00")
    Packages::Buy.new(bought, lisa, now: Time.current).call

    links = listed
    assert_matches_example "coach_packages.json", body
    assert_equal [ [ "New student", "waiting", "Sent Sat 12 Dec, 9:00 am · not bought yet" ], [ "Lisa Moh, for Chloe", "bought", "Bought Sun 13 Dec for S$750" ] ],
                 links.map { _1.values_at("student", "status", "line") }
    assert_equal [ true, false ], links.map { _1["share"].present? }

    @package.update!(status: "paused")
    assert_equal [ [ "paused", "Sent Sat 12 Dec, 9:00 am · closed while the package is paused" ], [ "bought", "Bought Sun 13 Dec for S$750" ] ],
                 listed.map { _1.values_at("status", "line") }

    # Deleting the package takes its unbought links off the list; what was bought stays.
    @package.update!(status: "deleted")
    assert_equal %w[bought], listed.map { _1["status"] }
  end

  test "a link whose package HiCoach's fee has passed says it waits for a price, not that the package is paused" do
    send_link(student: { new: true })
    Fee.create!(percent_hundredths: 500, flat_cents: 200, package_flat_cents: @package.price_cents, package_hour_cents: 75, starts_at: t("2027-01-05 00:00"))
    travel_to t("2027-01-05 09:00")
    assert_equal [ [ "paused", "Sent Sat 12 Dec 2026, 8:45 am · closed until you raise the package's price" ] ], listed.map { _1.values_at("status", "line") }
  end

  test "cancelling a link closes it for good; one that was bought can't be cancelled" do
    send_link(student: chloe)
    send_link(student: { new: true })
    mine, open = PackageLink.find_by!(payer: lisa), PackageLink.find_by!(payer: nil)

    delete "/api/v1/coach/package_links/#{open.id}", headers: auth(:daniel)
    assert_response :ok
    assert_equal [ mine.id ], body["links"].map { _1["id"] }
    assert_equal t("2026-12-12 08:45"), open.reload.cancelled_at
    assert_not PackageLinks::Page.open?(open)
    delete "/api/v1/coach/package_links/#{open.id}", headers: auth(:daniel)
    assert_equal [ 404, "not_found" ], refusal

    delete "/api/v1/coach/package_links/#{mine.id}", headers: auth(:other_coach)
    assert_equal [ 404, "not_found" ], refusal
    Packages::Buy.new(mine, lisa, now: Time.current).call
    delete "/api/v1/coach/package_links/#{mine.id}", headers: auth(:daniel)
    assert_equal [ 409, "package_link_bought" ], refusal
    assert_nil mine.reload.cancelled_at
  end
end
