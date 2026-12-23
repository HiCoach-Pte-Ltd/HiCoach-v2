require "test_helper"
require "minitest/mock"

# A switched-off account at each door of hicoach.app (spec, "Accounts that are switched off"): every
# way of signing in, a browser signed in before, and a switched-off coach's pages.
class WebSwitchedOffAccountsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SENTENCE = "This account has been switched off. Write to hello@hicoach.app if you think this is a mistake.".freeze

  # What a student is told about a coach whose account is switched off: no more than this.
  COACH_OFF = "This coach isn&#39;t taking bookings on HiCoach right now.".freeze

  setup { ActionMailer::Base.deliveries.clear }

  def lisa = users(:lisa)
  def coach = coach_profiles(:daniel)
  def now = t("2026-12-12 08:45")
  def switch_off(user) = user.update_columns(switched_off_at: Time.current)

  def password_sign_in(password = "correct-horse", return_to: "/home")
    post "/auth/password", params: { email: lisa.email, password: password, return_to: return_to }
  end

  def signed_in?
    get "/home"
    response.body.include?("Signed in as Lisa Moh")
  end

  def emailed_code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

  # The sentence, where the page shows its sign-in buttons.
  def assert_told_beside_sign_in
    assert_response :ok
    assert_select "p#sign-in-error[role=alert]:not([hidden])", SENTENCE
    assert_not_includes response.body, "Signed in as"
  end

  test "the right password is refused with the sentence beside the sign-in; a wrong one gets the usual words" do
    switch_off(lisa)

    password_sign_in
    assert_redirected_to "/home"
    follow_redirect!
    assert_told_beside_sign_in
    assert_not signed_in?

    password_sign_in("not-her-password")
    follow_redirect!
    assert_select "p#sign-in-error", "Email or password is not right."
  end

  test "Google and Apple sign-in to a switched-off account are refused with the sentence" do
    lisa.update_columns(google_uid: "g-lisa", apple_uid: "a-lisa")
    switch_off(lisa)

    Identity::GoogleToken.stub(:verify, { uid: "g-lisa", email: lisa.email, name: "Lisa", hd: nil }) do
      post "/auth/google", params: { credential: "x" }, as: :json
    end
    assert_equal [ 422, { "error" => SENTENCE } ], [ response.status, response.parsed_body ]

    Identity::AppleToken.stub(:verify, { uid: "a-lisa", email: nil }) { post "/auth/apple", params: { id_token: "x" }, as: :json }
    assert_equal [ 422, { "error" => SENTENCE } ], [ response.status, response.parsed_body ]
    assert_not signed_in?
  end

  test "signing up on hicoach.app with a switched-off account's email makes no second account" do
    switch_off(users(:priya))

    assert_no_difference("User.count") do
      Identity::GoogleToken.stub(:verify, { uid: "g-new", email: users(:priya).email, name: "Priya", hd: "example.sg" }) do
        post "/auth/google", params: { credential: "x" }, as: :json
      end
    end
    assert_equal [ 422, { "error" => SENTENCE } ], [ response.status, response.parsed_body ]
    assert_nil users(:priya).reload.google_uid
  end

  test "a browser signed in before is signed out at its next page and told why; switched on again it stays signed out" do
    password_sign_in
    assert signed_in?

    switch_off(lisa)
    get "/home"
    assert_told_beside_sign_in

    lisa.update_columns(switched_off_at: nil)
    assert_not signed_in?
  end

  test "switching off ends a browser's sign-in for good, even one that opened no page meanwhile; the person signs in afresh" do
    password_sign_in
    assert signed_in?

    Admin::AccountSwitches.off(lisa, reason: "Asked to be shut out", by: users(:marcus), now: Time.current)
    Admin::AccountSwitches.on(lisa.reload, by: users(:marcus), now: Time.current)

    assert_not signed_in?
    password_sign_in
    assert signed_in?
  end

  test "a form sent from a browser signed in before does nothing" do
    password_sign_in
    switch_off(lisa)

    post "/account/whatsapp_number", params: { whatsapp_number: "+6590000000", return_to: "/home" }

    assert_equal "+6591230006", lisa.reload.whatsapp_number
    assert_not signed_in?
  end

  test "forgotten password answers a switched-off account as it answers anyone, and sends nothing" do
    switch_off(lisa)

    perform_enqueued_jobs { post "/auth/forgot", params: { email: lisa.email, return_to: "/home" } }

    assert_redirected_to "/auth/reset?return_to=%2Fhome"
    follow_redirect!
    assert_response :ok
    assert_not_includes response.body, "switched off"
    assert_empty ActionMailer::Base.deliveries
  end

  test "a reset code sent before the account was switched off sets no password and signs nobody in" do
    perform_enqueued_jobs { post "/auth/forgot", params: { email: lisa.email, return_to: "/home" } }
    code = emailed_code
    before = lisa.reload.encrypted_password
    switch_off(lisa)

    post "/auth/reset", params: { code: code, password: "new-horse-battery", return_to: "/home" }

    assert_redirected_to "/home"
    follow_redirect!
    assert_told_beside_sign_in
    assert_equal before, lisa.reload.encrypted_password
  end

  test "a sign-in waiting for its emailed code ends when the account is switched off" do
    tom = User.create!(email: "tom@oldclub.example", name: "Tom Lee", whatsapp_number: "+6591230010", v1_google_uid: "g-tom")
    Identity::GoogleToken.stub(:verify, { uid: "g-tom", email: "tom.lee@newmail.example", name: "Tom", hd: nil }) do
      post "/auth/google", params: { credential: "x" }, as: :json
    end
    perform_enqueued_jobs { post "/auth/code", params: { return_to: "/home" } }
    code = emailed_code
    switch_off(tom)

    post "/auth/confirm", params: { code: code, return_to: "/home" }

    assert_redirected_to "/home"
    follow_redirect!
    assert_select "p#sign-in-error", "That sign-in has ended. Sign in with Google or Apple again."
    assert_not_includes response.body, "Signed in as"
    assert_nil tom.reload.google_uid
  end

  test "a switched-off coach's booking page is not found, by its address and by an older one" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachProfileOldSlug.create!(coach_profile: coach, slug: "coach-daniel")
    travel_to(now) { get "/daniel-reyes" }
    assert_response :ok

    switch_off(users(:daniel))

    travel_to(now) do
      [ "/daniel-reyes", "/daniel-reyes/custom", "/daniel-reyes/money" ].each do |path|
        get path
        assert_response :not_found, path
      end
      password_sign_in(return_to: "/home")
      assert_no_difference("Lesson.count") do
        post "/daniel-reyes/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], length: 60, location_name: "Kallang" }
      end
      assert_response :not_found
      # The older address answers the same at once: it doesn't forward first.
      get "/coach-daniel"
      assert_response :not_found
      get "/home"
      assert_select "a[href='/daniel-reyes']", count: 0
    end
  end

  test "a switched-off coach's chat page is not found, signed out or in, by its address and by an older one, and takes no message" do
    CoachProfileOldSlug.create!(coach_profile: coach, slug: "coach-daniel")
    get "/chat/daniel-reyes"
    assert_response :ok
    get "/chat/coach-daniel"
    assert_redirected_to "/chat/daniel-reyes"

    switch_off(users(:daniel))

    [ "/chat/daniel-reyes", "/chat/coach-daniel" ].each do |path|
      get path
      assert_response :not_found, "signed out, #{path}"
    end
    password_sign_in(return_to: "/home")
    [ "/chat/daniel-reyes", "/chat/coach-daniel", "/chat/daniel-reyes/messages" ].each do |path|
      get path
      assert_response :not_found, "signed in, #{path}"
    end
    assert_no_difference([ "Message.count", "Conversation.count" ]) do
      post "/chat/daniel-reyes/messages", params: { text: "Are you free on Sunday?" }
    end
    assert_response :not_found
  end

  test "a student's credit with a switched-off coach stays on their home, with words in place of Book and Message" do
    travel_to(now) do
      CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 180,
                          added_at: now, expires_on: Date.new(2027, 10, 1))
      password_sign_in
      get "/home"
      assert_select ".web-coach-card", text: /3 h of credit until 1 Oct 2027/
      assert_select ".web-coach-card a[href='/daniel-reyes']", "Book"

      switch_off(users(:daniel))
      get "/home"
      assert_select ".web-coach-card", text: /Daniel Reyes.*3 h of credit until 1 Oct 2027.*This coach isn't taking bookings on HiCoach right now\./m
      assert_select ".web-coach-card a", count: 0
    end
  end

  test "a package with a switched-off coach can't be set to renew: no Turn on, and an older page's button does nothing" do
    travel_to(now) do
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 5, price_cents: 50_000)
      batch = CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 300,
                                  added_at: now, expires_on: Date.new(2027, 12, 12))
      purchase = PackagePurchase.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), package: package, credit_batch: batch,
                                         hours: 5, price_cents: 50_000, expiry_weeks: 52, payout: "per_lesson", status: "paid",
                                         charged_cents: 50_000, paid_at: now)
      turn_on = "/account/packages/#{purchase.id}/auto_renew_on"
      give_card(lisa)
      password_sign_in
      get "/home"
      assert_select "form[action='#{turn_on}']"

      switch_off(users(:daniel))
      get "/home"
      assert_select ".web-coach-card", text: /Daniel Reyes/
      assert_not_includes response.body, "renew automatically"
      assert_no_enqueued_jobs(only: RenewPackageJob) { post turn_on }
      assert_not purchase.reload.auto_renew
    end
  end

  test "a parent link from someone whose account is now switched off reads as ended, and nobody joins through it" do
    travel_to(now) do
      invite = ParentLinks.create(lisa, learners(:chloe), now: now)
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
      page = "/parent/#{invite.display_code}"
      switch_off(lisa)

      get page
      assert_response :ok
      assert_select "h1", "This link can't be used"
      assert_select ".web-lines p", "This link has ended. Ask one of the child's parents for a new one."
      assert_not_includes response.body, "Sign in to join"
      assert_not_includes response.body, "switched off"

      post "/auth/password", params: { email: tom.email, password: "correct-horse", return_to: page }
      assert_no_difference([ "GuardianLink.where(parent: tom).count", "Notification.count" ]) { post "#{page}/join" }
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), "This link has ended. Ask one of the child's parents for a new one."
    end
  end

  test "a lesson link a switched-off coach sent before can't be confirmed" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: "2026-12-16T08:00:00+08:00",
      duration_minutes: 60, repeats: false, place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student"
    )
    link = LessonLinks::Create.new(coach, params, now: now).call
    switch_off(users(:daniel))

    travel_to(now) do
      password_sign_in(return_to: "/l/#{link.display_code}")
      post "/l/#{link.display_code}/confirm"
      follow_redirect!
      assert_includes response.body, COACH_OFF
    end
    assert_equal "waiting_for_student", link.first_lesson.reload.status
  end

  test "a package of a switched-off coach can't be bought, and their class can't be joined" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    package_link = PackageLink.create!(coach_profile: coach, package: package, payer: lisa, learner: learners(:chloe))
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2,
      title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                                           { students: 4, hourly_rate_cents: 5500 } ]
    ), now: now).call
    switch_off(users(:daniel))

    travel_to(now) do
      password_sign_in(return_to: "/home")
      assert_no_difference([ "PackagePurchase.count", "CreditBatch.count", "GroupClassPlace.count" ]) do
        post "/p/#{package_link.display_code}/buy"
        follow_redirect!
        assert_includes response.body, COACH_OFF
        post "/g/#{group_class.display_code}/join", params: { myself: "1" }
        follow_redirect!
        assert_includes response.body, COACH_OFF
      end
    end
  end
end
