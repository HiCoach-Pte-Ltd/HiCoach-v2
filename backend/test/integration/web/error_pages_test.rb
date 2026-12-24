require "test_helper"

# The pages in public/ that Rails shows when a request can't be answered: an address that isn't there,
# a form sent from a page left open too long, or a fault. A student sees them, so they are HiCoach's own.
class ErrorPagesTest < ActionDispatch::IntegrationTest
  FILES = Rails.root.glob("public/4*.html") + Rails.root.glob("public/5*.html")

  test "an address that isn't there says so in HiCoach's words, with a way on" do
    as_on_the_live_site { get "/no/such/page" }
    assert_response :not_found
    assert_select "h1", "This page isn't here"
    assert_select "a.button[href='/home']", "Go to HiCoach"
  end

  test "a form from a page left open too long says to load it again" do
    was = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    as_on_the_live_site { delete "/auth" }
    assert_response :unprocessable_content
    assert_select "p", /may have been open too long/
  ensure
    ActionController::Base.allow_forgery_protection = was
  end

  test "a fault never says that nothing happened, and points to the lessons" do
    page = Rails.root.join("public/500.html").read
    assert_includes page, "look at your lessons first: it may have gone through"
    assert_includes page, 'href="/lessons"'
  end

  test "all five share one look, with brand.css's colours, and load nothing but the icon" do
    assert_equal 5, FILES.size
    brand = Rails.root.join("app/assets/stylesheets/brand.css").read
    styles = FILES.map { |file| file.read[%r{<style>.*</style>}m] }
    assert_equal 1, styles.uniq.size
    styles.first.scan(/(--[a-z0-9-]+): (#\h{6});/).each { |name, hex| assert_match(/#{name}: #{hex};/, brand) }
    FILES.each do |file|
      assert_no_match(/application owner|—/, file.read)
      assert_includes file.read, %(<a href="#{WhatsappNumber.hicoach_url}">+65 9737 5966</a>)
      assert_equal [ "/icon.svg" ], file.read.scan(/<(?:link|script|img)[^>]+(?:href|src)="([^"]+)"/).flatten
    end
  end

  private

  # Tests normally show Rails' own error page for developers.
  def as_on_the_live_site
    env = Rails.application.env_config
    was = env.slice("action_dispatch.show_exceptions", "action_dispatch.show_detailed_exceptions")
    env.merge!("action_dispatch.show_exceptions" => :all, "action_dispatch.show_detailed_exceptions" => false)
    yield
  ensure
    env.merge!(was)
  end
end
