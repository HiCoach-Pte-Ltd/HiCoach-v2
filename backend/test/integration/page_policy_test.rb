require "test_helper"

# Another site can't show HiCoach's pages inside its own to have somebody press Pay or Approve without knowing.
class PagePolicyTest < ActionDispatch::IntegrationTest
  VIEWS = Rails.root.glob("app/views/**/*.erb").to_h { |view| [ view.relative_path_from(Rails.root).to_s, view.read ] }

  test "every page says that only HiCoach may show it inside another page" do
    [ "/explore", "/admin/sign_in" ].each do |page|
      get page
      assert_response :success
      policy = response.headers["Content-Security-Policy"]
      [ "frame-ancestors 'self'", "object-src 'none'", "base-uri 'self'" ].each { assert_includes policy.to_s, _1, page }
    end
  end

  test "every script on a page carries the word its answer allows, a new one each time" do
    words = [ "/explore", "/explore", "/admin/sign_in" ].map do |page|
      get page
      word = response.headers["Content-Security-Policy-Report-Only"][/\Ascript-src 'nonce-([^']+)' 'strict-dynamic' https:\z/, 1]
      assert_operator css_select("script").size, :>, 0, page
      assert_equal [ word ], css_select("script").pluck("nonce").uniq, page
      word
    end
    assert_equal words, words.uniq
  end

  test "an answer without scripts names none" do
    get "/api/v1/explore/coaches"
    assert_nil response.headers["Content-Security-Policy-Report-Only"]
  end

  # The browser will refuse these once the policy is in force, without a word on the page.
  test "no page has a script without that word, or one inside a button, a form, a picture or a link" do
    assert_empty VIEWS.select { |_, view| view.match?(/<script(?! nonce="<%= content_security_policy_nonce %>")/) }.keys
    assert_empty VIEWS.select { |_, view| view.match?(/[ {]on(submit|click|input|change|load|error|blur|focus|toggle|key\w+|mouse\w+|touch\w+)(=["']|: ["'])|javascript:/) }.keys
  end
end
