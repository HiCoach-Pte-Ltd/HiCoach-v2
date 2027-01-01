require "test_helper"
require_relative "../../lib/middleware/relative_redirects"

class RelativeRedirectsTest < ActiveSupport::TestCase
  def sent_to(location)
    app = ->(_env) { [ 302, { "location" => location }.compact, [] ] }
    RelativeRedirects.new(app).call(Rack::MockRequest.env_for("https://site.example/admin"))[1]["location"]
  end

  test "the site's own address is left out, and no other" do
    assert_equal "/admin/chats?view=all", sent_to("https://site.example/admin/chats?view=all")
    assert_equal "/", sent_to("http://site.example/")
    [ "https://accounts.google.com/x", "https://site.example.evil.com/", "https://site.example//evil.com", "https://site.example/\\evil.com", "/home", nil ].each do |left|
      left.nil? ? assert_nil(sent_to(left)) : assert_equal(left, sent_to(left))
    end
  end
end
