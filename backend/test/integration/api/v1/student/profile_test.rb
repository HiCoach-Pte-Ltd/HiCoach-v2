require "test_helper"

# The one question a new person is asked, answered "I'm a student or parent".
class StudentProfileApiTest < ActionDispatch::IntegrationTest
  def user = response.parsed_body["user"]
  def answer(headers) = post("/api/v1/student/profile", headers: headers, as: :json)

  def new_login
    User.create!(email: "wei.ling@example.sg", name: "Wei Ling Tan", roles: [], password: "correct-horse")
    post "/api/v1/sessions", params: { email: "wei.ling@example.sg", password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  test "a new login has no side until it answers, and is never made a coach" do
    headers = new_login
    assert_equal [], user["sides"]

    2.times do # sent twice by a phone with a bad connection
      assert_no_difference("CoachProfile.count") { answer(headers) }
      assert_response :ok
      assert_equal [ %w[student], %w[student] ], user.values_at("roles", "sides")
    end

    get "/api/v1/me", headers: headers
    assert_equal %w[student], user["sides"], "the next launch, or another phone, doesn't ask again"
  end

  test "a new login that picks coach gets the coach side" do
    post "/api/v1/coach/profile", headers: new_login, as: :json
    assert_equal %w[coach], user["sides"]
  end

  test "a parent who answers again keeps their roles" do
    answer(auth(:lisa))
    assert_equal [ %w[student parent], %w[student] ], user.values_at("roles", "sides")
  end

  test "a coach who answers has both sides and stays a coach" do
    answer(auth(:daniel))
    assert_equal [ %w[coach student], %w[coach student] ], user.values_at("roles", "sides")
  end

  test "it needs a sign-in" do
    post "/api/v1/student/profile", as: :json
    assert_response :unauthorized
  end
end
