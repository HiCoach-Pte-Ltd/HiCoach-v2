require "test_helper"

# The page someone reads after too many tries from one connection has a way on, for when the minute is over.
class Web::SlowDownPageTest < ActionDispatch::IntegrationTest
  test "a page that was opened is opened again" do
    too_many { get "/explore?page=2" }
    assert_response :too_many_requests
    assert_select "h1", "Try again in a minute"
    assert_select "a.web-button[href=?]", "http://www.example.com/explore?page=2", text: "Try again"
  end

  test "a form goes back to the page it was sent from, and never to another site" do
    too_many { post "/auth/google", headers: { "Referer" => "http://www.example.com/explore" } }
    assert_response :too_many_requests
    assert_select "a.web-button[href='http://www.example.com/explore']", "Try again"

    too_many { post "/auth/google", headers: { "Referer" => "https://elsewhere.example/page" } }
    assert_select "a.web-button[href='/home']", "Try again"
  end

  private

  def too_many(&) = ActionController::Base.cache_store.stub(:increment, ->(*, **) { 10_000 }, &)
end
