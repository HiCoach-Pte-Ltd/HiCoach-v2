require "test_helper"

# A coach's booking page name can't be one of hicoach.app's own addresses: the server's words, the website's
# pages, the app's top-level routes, and the phone app's copy of the list (mobile/lib/app/web_links.dart).
class CoachBookingPageReservedTest < ActiveSupport::TestCase
  def repo(*path) = Rails.root.join("..", *path)

  test "every page of the website is reserved" do
    pages = Dir[repo("website", "public", "*.html")].map { File.basename(_1, ".html") } - %w[index 404]
    assert_operator pages.size, :>=, 8
    assert_empty pages - Coach::BookingPage::RESERVED
  end

  # .well-known is left out: a booking page name can't have a dot (CoachProfile::SLUG_FORMAT).
  test "every top-level route of the server is reserved" do
    first_words = Rails.application.routes.routes.filter_map { _1.path.spec.to_s.split("/")[1]&.sub(/\(.*/, "") }
                       .reject { _1.empty? || _1.start_with?(":", "*", ".") || _1.end_with?("_historical_location") }.uniq
    assert_empty first_words - Coach::BookingPage::RESERVED
  end

  test "the phone app keeps the same list" do
    source = repo("mobile", "lib", "app", "web_links.dart").read
    kept = source[/const _kept = \{(.*?)\n\};/m, 1].scan(/'([a-z0-9-]+)'/).flatten
    assert_equal Coach::BookingPage::RESERVED.sort, kept.sort
  end

  test "a coach can't take one of them as a booking page name" do
    page = Coach::BookingPage.new(coach_profiles(:daniel))
    %w[get investors roadmap auth calendar emails webhooks].each do |name|
      error = assert_raises(Requests::Refused, name) { page.change!(name) }
      # Spelt as the rules ask, so the refusal isn't about the spelling.
      assert_equal [ "address_format", "HiCoach uses that address itself. Try another." ], [ error.code, error.message ]
    end
  end
end
