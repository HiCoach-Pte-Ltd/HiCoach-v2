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
    assert_equal({ "id" => users(:daniel).id, "name" => "Daniel Reyes", "roles" => [ "coach" ], "sides" => [ "coach" ], "whatsapp_number" => "+6591230001",
                   "name_needed" => false, "has_password" => true, "parent_question" => nil },
                 response.parsed_body["user"])
  end

  test "me without a valid token is 401 in the standard error shape" do
    get "/api/v1/me"
    assert_response :unauthorized
    assert_equal({ "error" => { "code" => "unauthorized", "message" => "Sign in to continue." } }, response.parsed_body)

    get "/api/v1/me", headers: bearer("not-a-token")
    assert_response :unauthorized
    assert_equal "unauthorized", response.parsed_body.dig("error", "code")
  end

  # Signs Daniel in, with `meanwhile` done once his password has been found right.
  def sign_in_while(&meanwhile)
    check = Identity::PasswordLogin.method(:call)
    Identity::PasswordLogin.stub(:call, ->(**given) { check.call(**given).tap { meanwhile.call(User.find(_1.id)) } }) do
      post "/api/v1/sessions", params: { email: users(:daniel).email, password: "correct-horse" }, as: :json
    end
  end

  test "a sign-in under way while the password changes makes no token" do
    users(:daniel).update!(password: "correct-horse")
    sign_in_while { |daniel| daniel.update!(password: "new-horse-battery") }
    assert_response :conflict
    assert_equal({ "code" => "password_just_changed", "message" => "Your password has just changed. Sign in again." }, response.parsed_body["error"])
    assert_empty users(:daniel).allowlisted_jwts
  end

  test "a sign-in under way while staff switch the account off makes no token" do
    users(:daniel).update!(password: "correct-horse")
    sign_in_while { |daniel| Identity::Access.shut!(daniel, :switched_off_at, now: Time.current) }
    assert_equal "account_switched_off", response.parsed_body.dig("error", "code")
    assert_empty users(:daniel).allowlisted_jwts
  end

  test "a token somebody made up from a real one is refused: another key, no signature, another person or a later end" do
    token = sign_in(:daniel)
    header, body, signature = token.split(".")
    claims = JSON.parse(Base64.urlsafe_decode64(body))
    pack = ->(words) { Base64.urlsafe_encode64(words.to_json, padding: false) }
    made_up = [ JWT.encode(claims, "somebody-else's-key", "HS256"),
                JWT.encode(claims, nil, "none"),
                [ pack.(alg: "none"), body, "" ].join("."),
                [ header, pack.(claims.merge("sub" => users(:lisa).id)), signature ].join("."),
                [ header, pack.(claims.merge("exp" => 10.years.from_now.to_i)), signature ].join(".") ]
    made_up.each_with_index do |fake, i|
      get "/api/v1/me", headers: bearer(fake)
      assert_response :unauthorized, "made up #{i}"
    end
    get "/api/v1/me", headers: bearer(token)
    assert_response :ok
  end

  NOT_USED = "You were signed out, because you hadn't opened the app here for 30 days. Sign in again to carry on and to " \
             "get notices on your phone.".freeze

  def me(token)
    get "/api/v1/me", headers: bearer(token)
    [ response.status, response.parsed_body.dig("error", "code") ].compact
  end

  test "a sign-in ends after 30 days without use, and says why, before and after its row is deleted at night" do
    token = sign_in(:daniel)
    assert_equal [ 200 ], me(token)
    travel 30.days + 1.minute do
      assert_equal [ 401, "sign_in_ran_out" ], me(token)
      assert_equal NOT_USED, response.parsed_body.dig("error", "message")

      AllowlistedJwt.sweep
      assert_equal [ 401, "sign_in_ran_out" ], me(token)
      # Not one that HiCoach never signed.
      assert_equal [ 401, "unauthorized" ], me("#{token[0..-6]}AAAAA")
    end
  end

  test "a phone left alone for 30 days ends, while the one in use stays signed in" do
    left, used = sign_in(:daniel), sign_in(:daniel)
    travel 20.days
    assert_equal [ 200 ], me(used)
    travel 11.days
    assert_equal [ 401, "sign_in_ran_out" ], me(left)
    assert_equal [ 200 ], me(used)
    AllowlistedJwt.sweep
    assert_equal [ 401, "unauthorized" ], me(left), "its row is gone, and it can't be told from a sign-in ended another way"
  end

  test "using the app keeps the sign-in, for a year at most" do
    token = sign_in(:daniel)
    16.times do
      travel 22.days
      assert_equal [ 200 ], me(token)
    end
    travel 14.days
    assert_operator users(:daniel).allowlisted_jwts.sole.exp, :<=, Time.current, "the row ends with the token"
    assert_equal [ 401, "sign_in_ran_out" ], me(token)
    assert_match "a long time since you signed in", response.parsed_body.dig("error", "message")
  end

  test "the date moves at most once a day" do
    token = sign_in(:daniel)
    row = users(:daniel).allowlisted_jwts.sole
    travel(23.hours) { assert_no_changes(-> { row.reload.exp }) { me(token) } }
    travel(25.hours) { assert_changes(-> { row.reload.exp }) { me(token) } }
  end

  test "a kept sign-in still ends at once with signing out and switching off, and stays ended" do
    ends = { "signed out" => ->(token) { delete "/api/v1/session", headers: bearer(token) },
             "switched off" => ->(_) { users(:daniel).with_lock { Identity::Access.shut!(users(:daniel), :switched_off_at, now: Time.current) } } }
    ends.each do |name, ending|
      token = sign_in(:daniel)
      travel 20.days
      assert_equal [ 200 ], me(token), name
      # Read before it ended, written after: the deleted row doesn't come back.
      row = users(:daniel).allowlisted_jwts.order(:created_at).last
      ending.call(token)
      row.used!(1.year.from_now, now: 2.days.from_now)
      assert_equal 401, me(token).first, name
      assert_empty users(:daniel).allowlisted_jwts.reload, name
    end
  end

  test "Google sign-in creates a login with no role the first time, and finds it the next" do
    Identity::GoogleToken.stub(:verify, { uid: "g-1", email: "new@gmail.com", name: "New Coach" }) do
      post "/api/v1/sessions/google", params: { id_token: "x", adult: true }, as: :json
      assert_response :created
      assert_equal [], response.parsed_body.dig("user", "roles")
      assert_equal "New Coach", response.parsed_body.dig("user", "name")
      assert_no_difference("User.count") { post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json }
      assert_response :created
    end
  end

  def google_sign_in(claims, params = {})
    Identity::GoogleToken.stub(:verify, { name: "Daniel", hd: nil }.merge(claims)) do
      post "/api/v1/sessions/google", params: { id_token: "x" }.merge(params), as: :json
    end
  end

  def assert_signed_in_as(user)
    assert_response :created
    assert response.parsed_body["token"].present?
    assert_equal user.id, response.parsed_body.dig("user", "id")
  end

  test "Google sign-in with a Gmail address joins the email login with that address" do
    daniel = users(:daniel)
    daniel.update!(email: "daniel@gmail.com")
    assert_no_difference("User.count") { google_sign_in(uid: "g-2", email: "daniel@gmail.com") }
    assert_signed_in_as daniel
    assert_equal "g-2", daniel.reload.google_uid
    assert daniel.valid_password?("correct-horse"), "email login still works"
  end

  test "a googlemail.com address joins too" do
    users(:daniel).update!(email: "daniel@googlemail.com")
    google_sign_in(uid: "g-2", email: "daniel@googlemail.com")
    assert_signed_in_as users(:daniel)
    assert_equal "g-2", users(:daniel).reload.google_uid
  end

  test "the Gmail domain is matched ignoring case" do
    users(:daniel).update!(email: "daniel@gmail.com")
    google_sign_in(uid: "g-2", email: "Daniel@Gmail.COM")
    assert_signed_in_as users(:daniel)
    assert_equal "g-2", users(:daniel).reload.google_uid
  end

  test "a Google Workspace account (hd claim) joins the email login with that address" do
    google_sign_in(uid: "g-2", email: "Daniel@example.sg", hd: "example.sg")
    assert_signed_in_as users(:daniel)
    assert_equal "g-2", users(:daniel).reload.google_uid
  end

  test "any other address needs the account's password first and is not linked" do
    assert_no_difference("User.count") { google_sign_in(uid: "g-2", email: "Daniel@example.sg") }
    assert_response :conflict
    assert_equal({ "error" => { "code" => "password_needed",
                                "message" => "This email already has a HiCoach account. Enter its password once to sign in with Google from now on.",
                                "email" => "daniel@example.sg" } }, response.parsed_body)
    assert_nil users(:daniel).reload.google_uid
  end

  test "only gmail.com and googlemail.com themselves count as Gmail" do
    %w[daniel@evilgmail.com daniel@gmail.com.evil.org daniel@mail.gmail.com daniel@gmail.com.].each_with_index do |email, i|
      users(:daniel).update!(email: email)
      google_sign_in(uid: "g-#{i}", email: email)
      assert_response :conflict, email
      assert_equal "password_needed", response.parsed_body.dig("error", "code"), email
      assert_nil users(:daniel).reload.google_uid, email
    end
  end

  test "a Google account made again with the same email is told how to get in, and is never linked" do
    said = lambda do
      google_sign_in({ uid: "g-new", email: "daniel@example.sg" }, password: "correct-horse")
      refute response.successful?
      assert_equal "g-old", users(:daniel).reload.google_uid
      response.parsed_body.dig("error", "message")
    end
    start = "This email's HiCoach account is linked to a different Google account."
    users(:daniel).update_columns(google_uid: "g-old")
    assert_equal "#{start} Sign in with your email and password.", said.call
    users(:daniel).update_columns(encrypted_password: nil, apple_uid: "a-1")
    assert_equal "#{start} Sign in with Apple.", said.call
    users(:daniel).update_columns(apple_uid: nil)
    assert_equal "#{start} Use that one. If you can't any more, write to hello@hicoach.app.", said.call
    users(:daniel).update_columns(switched_off_at: Time.current)
    assert_equal Identity::Access::SWITCHED_OFF, said.call
  end

  test "a blank password counts as no password" do
    google_sign_in({ uid: "g-2", email: "daniel@example.sg" }, password: "")
    assert_response :conflict
    assert_equal "password_needed", response.parsed_body.dig("error", "code")
    assert_nil users(:daniel).reload.google_uid
  end

  test "with the right password the Google sign-in is linked and signs in" do
    google_sign_in({ uid: "g-2", email: "daniel@example.sg" }, password: "correct-horse")
    assert_signed_in_as users(:daniel)
    assert_equal "g-2", users(:daniel).reload.google_uid

    google_sign_in(uid: "g-2", email: "daniel@example.sg")
    assert_signed_in_as users(:daniel)
  end

  test "a wrong password is the same answer as a wrong email-and-password login, and nothing is linked" do
    post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "nope" }, as: :json
    wrong = [ response.status, response.parsed_body ]

    google_sign_in({ uid: "g-2", email: "daniel@example.sg" }, password: "nope")
    assert_equal wrong, [ response.status, response.parsed_body ]
    assert_nil users(:daniel).reload.google_uid
  end

  test "the password is checked by the email-and-password login check" do
    calls = []
    check = ->(email:, password:) { calls << [ email, password ]; nil }
    Identity::PasswordLogin.stub(:call, check) do
      google_sign_in({ uid: "g-2", email: "daniel@example.sg" }, password: "correct-horse")
    end
    assert_equal [ [ "daniel@example.sg", "correct-horse" ] ], calls
    assert_equal "invalid_login", response.parsed_body.dig("error", "code")
    assert_nil users(:daniel).reload.google_uid
  end

  test "an account with no password (made with Apple) is not linked, even with a password" do
    apple = User.create!(email: "mei@example.sg", name: "Mei", apple_uid: "a-9")
    [ {}, { password: "anything" } ].each do |params|
      google_sign_in({ uid: "g-3", email: "mei@example.sg" }, **params)
      assert_response :conflict
      assert_equal({ "error" => { "code" => "sign_in_another_way",
                                  "message" => "This email already has a HiCoach account. Sign in with Apple, as you did before." } },
                   response.parsed_body)
    end
    assert_nil apple.reload.google_uid
  end

  test "someone who closed starts again, empty, with the same Google account and email, and the closed account stays shut" do
    lisa = users(:lisa)
    lisa.update_columns(google_uid: "g-3", encrypted_password: nil, closed_at: 1.year.ago)

    google_sign_in({ uid: "g-3", email: lisa.email, name: "Lisa Wong" }, adult: true)
    assert_response :created
    again = User.find_by!(google_uid: "g-3")
    assert_not_equal lisa.id, again.id
    assert_equal [ lisa.email, [], nil, nil ], [ again.email, again.roles, again.closed_at, again.coach_profile ]
    assert_empty Lesson.where(payer: again)
    assert_empty Learner.where(user: again)
    assert_equal [ lisa.email, nil, true ], [ lisa.reload.email, lisa.google_uid, lisa.closed_at.present? ]

    # Every door opens the new one from now on.
    assert_no_difference("User.count") { google_sign_in({ uid: "g-3", email: lisa.email }) }
    again.update!(password: "a-new-password")
    assert_equal again, Identity::PasswordLogin.call(email: lisa.email, password: "a-new-password")
    Identity::PasswordReset.send_code(lisa.email)
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]
    assert_equal again, Identity::PasswordReset.finish(email: lisa.email, code: code, password: "another-password", place: "app")
    assert_nil lisa.reload.encrypted_password
  end

  test "someone who closed a moved account starts again with the Google account v1 kept, also for an address Google doesn't vouch for" do
    closed = User.create!(email: "mei@example.sg", name: "Mei", closed_at: Time.current, v1_google_uid: "g-3")
    google_sign_in({ uid: "g-3", email: "mei@example.sg", name: "Mei" }, adult: true)
    assert_response :created
    assert_nil closed.reload.google_uid
    assert_equal [ "mei@example.sg", nil ], User.find_by!(google_uid: "g-3").then { [ _1.email, _1.closed_at ] }
  end

  test "somebody staff switched off can't start again with the same email" do
    User.create!(email: "mei@gmail.com", name: "Mei", google_uid: "g-3", switched_off_at: Time.current)
    assert_no_difference "User.count" do
      %w[g-3 g-4].each do |uid|
        google_sign_in({ uid: uid, email: "mei@gmail.com" })
        assert_equal [ 403, Identity::Access::SWITCHED_OFF ], [ response.status, response.parsed_body.dig("error", "message") ]
      end
    end
  end

  test "nor once HiCoach has closed that account, 3 years later" do
    [ "mei@gmail.com", "mei@example.sg" ].each do |email|
      off = User.create!(email: email, name: "Mei", google_uid: "g-of-#{email}", switched_off_at: 4.years.ago, closed_at: 1.year.ago)
      assert_no_difference "User.count" do
        [ "g-of-#{email}", "g-other" ].each do |uid|
          google_sign_in({ uid: uid, email: email }, adult: true)
          assert_equal [ 403, Identity::Access::CLOSED ], [ response.status, response.parsed_body.dig("error", "message") ], "#{uid}, #{email}"
        end
      end
      assert_equal "g-of-#{email}", off.reload.google_uid
    end
  end

  test "an Apple-made account with a Gmail address is linked, as Google vouches for the inbox" do
    apple = User.create!(email: "mei@gmail.com", name: "Mei", apple_uid: "a-9")
    google_sign_in(uid: "g-3", email: "mei@gmail.com")
    assert_signed_in_as apple
  end

  test "a brand-new email on another domain still creates a user" do
    assert_difference("User.count", 1) { google_sign_in({ uid: "g-4", email: "new@example.sg" }, adult: true) }
    assert_response :created
  end

  # Spec, "Sign-in": the youngest age for your own sign-in is 18.
  test "someone new is asked if they are 18 or over, and nothing about them is kept until they say so" do
    asked = { "error" => { "code" => "adult_needed", "message" => "Only people of 18 and over have their own sign-in. " \
                           "Under 18? A parent makes the account and adds you as their child." } }
    assert_no_difference([ "User.count", "SecurityEvent.count", "AppleLink.count" ]) do
      [ { adult: false }, { adult: nil }, { adult: "true" }, { adult: false, password: "guess-1234" } ].each do |sent|
        google_sign_in({ uid: "g-new", email: "new@gmail.com" }, sent)
        assert_response :conflict
        assert_equal asked, response.parsed_body
      end
      Identity::AppleToken.stub(:verify, { uid: "a-new", email: "new@example.sg" }) do
        post "/api/v1/sessions/apple", params: { identity_token: "x", authorization_code: "one", adult: false }, as: :json
        assert_equal asked, response.parsed_body
      end
    end
  end

  # Build 28, on the test phones, doesn't know the question. Goes with the first store release (docs/deploy/releases.md).
  test "an app that can't ask, and so sends no `adult`, still makes an account" do
    assert_difference("User.count", 2) do
      google_sign_in({ uid: "g-28", email: "new@gmail.com" })
      assert_response :created
      Identity::AppleToken.stub(:verify, { uid: "a-28", email: "new@example.sg" }) do
        post "/api/v1/sessions/apple", params: { identity_token: "x", name: "Mei Lim" }, as: :json
        assert_response :created
      end
    end
  end

  test "a Google token that fails the check is refused" do
    Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
      post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
      assert_response :unauthorized
      assert_equal "invalid_token", response.parsed_body.dig("error", "code")
    end
  end

  test "a new Apple or Google sign-in that gives no name is asked for one; one that gives a name isn't" do
    { "Mei Lim" => false, "  " => true, nil => true }.each_with_index do |(name, asked), i|
      Identity::AppleToken.stub(:verify, { uid: "a-#{i}", email: "x7k2m9#{i}@privaterelay.appleid.com" }) do
        post "/api/v1/sessions/apple", params: { identity_token: "x", name: name, adult: true }, as: :json
        assert_response :created
        assert_equal asked, response.parsed_body.dig("user", "name_needed"), name.inspect
      end
    end
    google_sign_in({ uid: "g-77", email: "ana.lim1990@gmail.com", name: nil }, adult: true)
    assert response.parsed_body.dig("user", "name_needed")
  end

  test "Apple sign-in creates a login with the name the app sends, and finds it the next time without an email" do
    Identity::AppleToken.stub(:verify, { uid: "a-1", email: "relay@privaterelay.appleid.com" }) do
      post "/api/v1/sessions/apple", params: { identity_token: "x", name: "Mei Lim", adult: true }, as: :json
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
