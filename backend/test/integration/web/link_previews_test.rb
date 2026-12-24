require "test_helper"

# What WhatsApp shows for a hicoach.app link sent to someone (og: tags), read signed out as WhatsApp reads it.
# A coach's own page says whose it is; a private link names nobody (spec, "Link addresses"). Sat 12 Dec 2026.
class WebLinkPreviewsTest < ActionDispatch::IntegrationTest
  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-12 08:45")
  NAMES = [ "Daniel", "Lisa", "Moh", "Chloe", "East Coast", "16 Dec" ].freeze

  setup do
    travel_to NOW
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  def coach = coach_profiles(:daniel)

  def preview(path)
    get path
    %w[title description image site_name].to_h { |tag| [ tag, css_select("meta[property='og:#{tag}']").sole["content"] ] }
  end

  def assert_names_nobody(shown)
    NAMES.each { |name| assert_not_includes shown.values.join(" "), name }
    assert_equal WebAddress.url("icon.png"), shown["image"]
  end

  def make_class(listed:)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "East Coast", capacity: 2,
               min_students: 1, title: "Beginners' clinic", listed: listed,
               rates: [ { students: 1, hourly_rate_cents: 10_000 }, { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: NOW).call
  end

  test "a coach's page, packages and reviews show the coach's name, sport and photo" do
    shown = preview("/daniel-reyes")
    assert_equal "Daniel Reyes · HiCoach", shown["title"]
    assert_equal "Tennis lessons with Daniel. See free times and prices.", shown["description"]
    assert_equal coach.photo_url, shown["image"]
    assert_equal "HiCoach", shown["site_name"]
    assert_equal "Packages with Daniel Reyes · HiCoach", preview("/daniel-reyes/packages")["title"]
    assert_equal "Reviews of Daniel Reyes · HiCoach", preview("/daniel-reyes/reviews")["title"]

    coach.update!(photo_url: nil)
    assert_equal WebAddress.url("icon.png"), preview("/daniel-reyes")["image"], "no photo: the logo, at its full address"
  end

  test "a lesson link says what it is and nobody's name, even when the lesson's title has one" do
    link = LessonLinks::Create.new(coach, ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false, place_chosen_by: "coach",
      location_name: "East Coast", court_booker: "student", title: "Chloe's serve"
    ), now: NOW).call
    shown = preview("/l/#{link.display_code}")
    assert_equal "A lesson link from your coach", shown["title"]
    assert_equal "Open it to see the lesson, then accept or decline.", shown["description"]
    assert_names_nobody shown
    # A browser's "Share" sends the tab's title along.
    assert_select "title", "Lesson with Daniel Reyes · HiCoach"

    travel_to NOW + 10.days
    assert_equal shown, preview("/l/#{link.display_code}"), "the same once it has closed"
  end

  test "a package link, a parent's invite and a link that isn't right name nobody" do
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    package_link = PackageLink.create!(coach_profile: coach, package: package, payer: users(:lisa), learner: learners(:chloe))
    invite = ParentLinks.create(users(:lisa), learners(:chloe), now: NOW)

    { "/p/#{package_link.display_code}" => "A lesson package from your coach",
      "/parent/#{invite.display_code}" => "An invite to join a family on HiCoach",
      "/l/AAAAA-BBBBB" => "HiCoach" }.each do |path, title|
      shown = preview(path)
      assert_equal title, shown["title"]
      assert_names_nobody shown
    end
    # The tab's title stays in the browser's history and shows on a shared screen.
    preview("/parent/#{invite.display_code}")
    assert_select "head title", "Family invite · HiCoach"
  end

  test "a class anyone can find says which it is; one only for people with the link names nobody" do
    open_class = make_class(listed: true)
    assert_equal "Beginners' clinic with Daniel Reyes", preview("/g/#{open_class.display_code}")["title"]

    open_class.update!(listed: false)
    shown = preview("/g/#{open_class.display_code}")
    assert_equal "A group class on HiCoach", shown["title"]
    assert_names_nobody shown
  end
end
