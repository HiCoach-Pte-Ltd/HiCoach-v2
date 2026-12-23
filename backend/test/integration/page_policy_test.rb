require "test_helper"

# Another site can't show HiCoach's pages inside its own to have somebody press Pay or Approve without knowing.
class PagePolicyTest < ActionDispatch::IntegrationTest
  test "every page says that only HiCoach may show it inside another page" do
    [ "/explore", "/admin/sign_in" ].each do |page|
      get page
      assert_response :success
      policy = response.headers["Content-Security-Policy"]
      [ "frame-ancestors 'self'", "object-src 'none'", "base-uri 'self'" ].each { assert_includes policy.to_s, _1, page }
    end
  end
end
