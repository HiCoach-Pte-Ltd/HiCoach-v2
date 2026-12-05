require "test_helper"
require "minitest/mock"

class Api::V1::SessionsTest < ActionDispatch::IntegrationTest
  test "email and password sign-in returns a token and the user" do
    post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "correct-horse" }, as: :json
    assert_response :created
    assert response.parsed_body["token"].present?
    assert_equal %w[coach], response.parsed_body.dig("user", "roles")
    assert_equal "Daniel Reyes", response.parsed_body.dig("user", "name")
    assert_equal users(:daniel).id, response.parsed_body.dig("user", "id")
  end

  test "email is matched ignoring case and surrounding spaces" do
    post "/api/v1/sessions", params: { email: "  Daniel@Example.SG ", password: "correct-horse" }, as: :json
    assert_response :created
  end

  test "test_unknown_email_and_wrong_password_look_the_same" do
    post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "nope" }, as: :json
    wrong = [ response.status, response.parsed_body ]
    post "/api/v1/sessions", params: { email: "nobody@example.sg", password: "nope" }, as: :json
    assert_equal wrong, [ response.status, response.parsed_body ]
    assert_equal 401, response.status
    assert_equal "invalid_login", response.parsed_body.dig("error", "code")
  end

  test "a login with no password (Google or Apple only) cannot sign in with any password, and looks like a wrong password" do
    social_only = User.create!(email: "social@example.sg", name: "Social Only", google_uid: "g-9")
    assert_nil social_only.encrypted_password

    post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "nope" }, as: :json
    wrong = [ response.status, response.parsed_body ]

    [ "", "nope", "correct-horse" ].each do |password|
      post "/api/v1/sessions", params: { email: "social@example.sg", password: password }, as: :json
      assert_equal wrong, [ response.status, response.parsed_body ], "password #{password.inspect}"
    end
    post "/api/v1/sessions", params: { email: "social@example.sg" }, as: :json
    assert_equal wrong, [ response.status, response.parsed_body ], "no password at all"
    assert_equal "invalid_login", response.parsed_body.dig("error", "code")
  end

  test "sign-out revokes the token" do
    token = sign_in(:daniel)
    get "/api/v1/me", headers: bearer(token)
    assert_response :success

    assert_difference("AllowlistedJwt.count", -1) do
      delete "/api/v1/session", headers: bearer(token)
    end
    assert_response :no_content

    get "/api/v1/me", headers: bearer(token)
    assert_response :unauthorized
  end

  test "the .json form of the sign-out URL is not routable, so 204 never comes without revocation" do
    token = sign_in(:daniel)
    assert_no_difference("AllowlistedJwt.count") { delete "/api/v1/session.json", headers: bearer(token) }
    assert_response :not_found
    get "/api/v1/me", headers: bearer(token)
    assert_response :success
  end

  test "every sign-out that answers 204 has revoked the token" do
    token = sign_in(:daniel)
    delete "/api/v1/session", headers: bearer(token), as: :json
    assert_response :no_content
    get "/api/v1/me", headers: bearer(token)
    assert_response :unauthorized
  end

  test "signing out one token leaves the user's other sign-ins working" do
    first = sign_in(:daniel)
    second = sign_in(:daniel)
    delete "/api/v1/session", headers: bearer(first)
    get "/api/v1/me", headers: bearer(second)
    assert_response :success
  end

  test "sign-out without a token is refused" do
    delete "/api/v1/session"
    assert_response :unauthorized
    assert_equal "unauthorized", response.parsed_body.dig("error", "code")
  end

  test "me returns the signed-in user" do
    get "/api/v1/me", headers: bearer(sign_in(:daniel))
    assert_response :success
    assert_equal({ "id" => users(:daniel).id, "name" => "Daniel Reyes", "roles" => [ "coach" ] }, response.parsed_body["user"])
  end

  test "me without a valid token is 401 in the standard error shape" do
    get "/api/v1/me"
    assert_response :unauthorized
    assert_equal({ "error" => { "code" => "unauthorized", "message" => "Sign in to continue." } }, response.parsed_body)

    get "/api/v1/me", headers: bearer("not-a-token")
    assert_response :unauthorized
    assert_equal "unauthorized", response.parsed_body.dig("error", "code")
  end

  test "a token that has expired is refused" do
    token = sign_in(:daniel)
    travel 31.days do
      get "/api/v1/me", headers: bearer(token)
      assert_response :unauthorized
    end
  end

  test "Google sign-in creates a login with no role the first time, and finds it the next" do
    Identity::GoogleToken.stub(:verify, { uid: "g-1", email: "new@gmail.com", name: "New Coach" }) do
      post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
      assert_response :created
      assert_equal [], response.parsed_body.dig("user", "roles")
      assert_equal "New Coach", response.parsed_body.dig("user", "name")
      assert_no_difference("User.count") { post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json }
      assert_response :created
    end
  end

  test "Google sign-in with the email of an email login is the same user and links the uid" do
    Identity::GoogleToken.stub(:verify, { uid: "g-2", email: "Daniel@example.sg", name: "Daniel" }) do
      assert_no_difference("User.count") { post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json }
    end
    assert_response :created
    assert_equal users(:daniel).id, response.parsed_body.dig("user", "id")
    assert_equal "g-2", users(:daniel).reload.google_uid
    assert users(:daniel).valid_password?("correct-horse"), "email login still works"
  end

  test "a Google token that fails the check is refused" do
    Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
      post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
      assert_response :unauthorized
      assert_equal "invalid_token", response.parsed_body.dig("error", "code")
    end
  end

  test "Apple sign-in creates a login with the name the app sends, and finds it the next time without an email" do
    Identity::AppleToken.stub(:verify, { uid: "a-1", email: "relay@privaterelay.appleid.com" }) do
      post "/api/v1/sessions/apple", params: { identity_token: "x", name: "Mei Lim" }, as: :json
      assert_response :created
      assert_equal "Mei Lim", response.parsed_body.dig("user", "name")
      assert_equal [], response.parsed_body.dig("user", "roles")
    end
    Identity::AppleToken.stub(:verify, { uid: "a-1", email: nil }) do
      assert_no_difference("User.count") { post "/api/v1/sessions/apple", params: { identity_token: "x" }, as: :json }
      assert_response :created
    end
  end

  test "an Apple token that fails the check is refused" do
    Identity::AppleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
      post "/api/v1/sessions/apple", params: { identity_token: "x" }, as: :json
      assert_response :unauthorized
    end
  end

  test "a first Apple sign-in with no email is refused" do
    Identity::AppleToken.stub(:verify, { uid: "a-2", email: nil }) do
      assert_no_difference("User.count") { post "/api/v1/sessions/apple", params: { identity_token: "x" }, as: :json }
      assert_response :unauthorized
    end
  end

  test "a missing id_token is a 400 in the standard error shape" do
    post "/api/v1/sessions/google", params: {}, as: :json
    assert_response :bad_request
    assert_equal "bad_request", response.parsed_body.dig("error", "code")
  end

  test "when Google's keys cannot be fetched the answer is 503, not a crash" do
    Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::ProviderUnavailable }) do
      post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
      assert_response :service_unavailable
      assert_equal "provider_unavailable", response.parsed_body.dig("error", "code")
    end
  end
end
