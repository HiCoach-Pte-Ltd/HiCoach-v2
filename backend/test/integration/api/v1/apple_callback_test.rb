require "test_helper"

class Api::V1::AppleCallbackTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/sessions/apple/callback".freeze
  PREFIX = "intent://callback?".freeze
  SUFFIX = "#Intent;package=com.app.hiCoach;scheme=signinwithapple;end".freeze

  def post_callback(params)
    post PATH, params: params
  end

  def location_query
    location = response.headers["Location"]
    assert location.start_with?(PREFIX), "unexpected Location #{location}"
    assert location.end_with?(SUFFIX), "unexpected Location #{location}"
    location.delete_prefix(PREFIX).delete_suffix(SUFFIX)
  end

  test "answers 307 with the intent URL carrying Apple's parameters in order" do
    post_callback(state: "s1", user: '{"name":{"firstName":"Mei"}}', id_token: "idt", code: "c1")
    assert_response :temporary_redirect
    expected = URI.encode_www_form([ [ "code", "c1" ], [ "id_token", "idt" ], [ "state", "s1" ], [ "user", '{"name":{"firstName":"Mei"}}' ] ])
    assert_equal "#{PREFIX}#{expected}#{SUFFIX}", response.headers["Location"]
  end

  test "drops every parameter that is not one of Apple's" do
    post_callback(code: "c1", evil: "1", authenticity_token: "x", package: "com.bad", scheme: "http")
    assert_equal "code=c1", location_query
  end

  test "skips absent parameters" do
    post_callback(state: "only-state")
    assert_equal "state=only-state", location_query
  end

  test "passes a user cancellation through" do
    post_callback(error: "user_cancelled_authorize", state: "s1")
    assert_response :temporary_redirect
    assert_equal "state=s1&error=user_cancelled_authorize", location_query
  end

  test "values cannot break out of the query" do
    nasty = 'a&b=c #d;end "x" {"k":"v&w=1"}'
    post_callback(code: nasty, state: "x#Intent;package=evil;end")
    query = location_query
    assert_not_includes query, "#"
    assert_not_includes query, " "
    assert_equal [ [ "code", nasty ], [ "state", "x#Intent;package=evil;end" ] ], URI.decode_www_form(query)
    assert_equal 1, response.headers["Location"].scan("#Intent;").size
  end

  test "needs no authentication" do
    post_callback(code: "c1")
    assert_response :temporary_redirect
  end

  test "is not cacheable" do
    post_callback(code: "c1")
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "ignores a session or bearer token: it creates no session" do
    assert_no_difference -> { User.count } do
      post PATH, params: { code: "c1" }, headers: { "Authorization" => "Bearer nope" }
    end
    assert_response :temporary_redirect
  end

  test "the log does not show the tokens, code, user or the redirect target" do
    io = StringIO.new
    old = ActionController::Base.logger
    ActionController::Base.logger = ActiveSupport::Logger.new(io)
    begin
      post_callback(code: "SECRETCODE", id_token: "SECRETIDT", user: "SECRETUSER", state: "s1")
    ensure
      ActionController::Base.logger = old
    end
    log = io.string
    assert_includes log, "Redirected to", "the redirect was not logged, so this test checks nothing"
    %w[SECRETCODE SECRETIDT SECRETUSER].each { |s| assert_not_includes log, s }
  end
end
