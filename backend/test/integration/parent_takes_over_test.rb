require "test_helper"
require "integration/admin/admin_test_helper"

# One of the old app's students under 18 signs in with their own login: a parent takes it over (spec, "Sign-in").
# Lisa stands for the student here; her lessons with Daniel, credit and card are the fixtures'.
class ParentTakesOverTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActiveJob::TestHelper

  MAY = "may.moh@example.sg".freeze

  setup do
    ActionMailer::Base.deliveries.clear
    users(:lisa).update!(parent_needed: true, whatsapp_number: "+6591234567")
    travel_to(t("2026-12-12 08:45"))
  end

  def lisa = users(:lisa)

  def own_learner = @own_learner ||= Learner.find_or_create_by!(user: lisa) { _1.name = lisa.name }

  def sign_in_on_the_web
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
  end

  # The code emailed to an address, asked for on hicoach.app or in the app.
  def code_to(email = MAY, phone: nil)
    perform_enqueued_jobs do
      if phone then post "/api/v1/me/parent/code", params: { email: email }, headers: phone, as: :json
      else post "/account/parent/code", params: { email: email, return_to: "/home" }
      end
    end
    ActionMailer::Base.deliveries.reverse.find { _1.to == [ email.strip.downcase ] }&.text_part&.body.to_s[/^\d{8}$/]
  end

  def answer(code, **sent) = post("/account/parent", params: { code: code, name: "May Moh", adult: "1", password: "tennis-on-sunday", return_to: "/home", **sent })

  def answer_in_the_app(code, phone, email: MAY, **sent)
    post "/api/v1/me/parent", params: { email: email, code: code, name: "May Moh", adult: true, password: "tennis-on-sunday", **sent }, headers: phone, as: :json
  end

  def mails_to(email) = ActionMailer::Base.deliveries.select { _1.to == [ email ] }.map(&:subject)

  test "hicoach.app asks for a parent before the page, and the student becomes a child under the login" do
    child = own_learner
    sign_in_on_the_web
    get "/home"
    assert_select "h1", "This becomes a parent's account"
    assert_select "input[type=email][name=email][autocomplete=email][required]"
    assert_select "#email-rule", "The parent's own, not the child's. HiCoach emails a code to it, and from then on you sign in with it."
    code = code_to(" May.Moh@Example.sg ")
    assert_redirected_to "/home"
    follow_redirect!
    assert_select "p[role=status]", /HiCoach emails a code to may.moh@example.sg.\s+Each code lasts 15 minutes./
    assert_select "label", "I'm Lisa Moh's parent, and I'm 18 or over"
    assert_select "a[href='#{WhatsappNumber.hicoach_url}']", "Message HiCoach"

    money = -> { [ Lesson, CreditBatch, PaymentCard, CoachStudent, Conversation ].map { |model| model.order(:id).map(&:attributes) } }
    before = money.call
    answer(code, name: " May  Moh ")
    assert_redirected_to "/home"
    assert_equal before, money.call, "lessons, credit, the card and the chats stay as they are"

    assert_equal [ "May Moh", MAY, false ], lisa.reload.slice(:name, :email, :parent_needed).values
    assert_includes lisa.roles, "parent"
    assert_not_includes lisa.roles, "student"
    assert_equal [ nil, "Lisa Moh", [ lisa ] ], [ child.reload.user_id, child.name, ParentLinks.parents(child) ]
    assert_includes Children.acting_for(lisa), child

    # Signed out here too, and told how to go on.
    follow_redirect!
    assert_select ".web-notice", "This is May Moh's account now, and everyone is signed out. Sign in with may.moh@example.sg and the new password to go on."
    assert_select ".web-sign-in"
    post "/auth/password", params: { email: lisa.email, password: "tennis-on-sunday", return_to: "/home" }
    get "/home"
    assert_select ".web-sign-in", 0
    assert_select "h1", { text: "This becomes a parent's account", count: 0 }
  end

  test "nothing of the child's opens the login from that moment" do
    childs = lisa.email
    lisa.update_columns(google_uid: "g-lisa", apple_uid: "a-lisa", v1_google_uid: "g-old", v1_apple_uid: "a-old", inactive_told_at: 1.day.ago,
                        reminder_emails_stopped_at: 1.day.ago)
    sign_in_on_the_web
    childs_phone = auth(:lisa)
    childs_browser = open_session
    childs_browser.post "/auth/password", params: { email: childs, password: "correct-horse", return_to: "/home" }
    code = code_to
    perform_enqueued_jobs { answer(code) }

    get "/api/v1/me", headers: childs_phone
    assert_response :unauthorized
    childs_browser.get "/home"
    assert_includes childs_browser.response.body, "web-sign-in"
    [ [ childs, "correct-horse" ], [ childs, "tennis-on-sunday" ], [ MAY, "correct-horse" ] ].each do |email, password|
      post "/api/v1/sessions", params: { email: email, password: password }, as: :json
      assert_response :unauthorized
    end
    assert_equal [ nil ] * 6, lisa.reload.slice(:google_uid, :apple_uid, :v1_google_uid, :v1_apple_uid, :inactive_told_at, :reminder_emails_stopped_at).values
    # Their Google account is somebody new's now, who has to be 18.
    assert_raises(Identity::SocialLogin::AdultNeeded) { Identity::SocialLogin.google({ uid: "g-lisa", email: childs, name: "Lisa" }) }

    ActionMailer::Base.deliveries.clear
    [ childs, MAY ].each { |email| perform_enqueued_jobs { post "/auth/forgot", params: { email: email } } }
    assert_equal [ [], [ "Your code to set a new HiCoach password" ] ], [ mails_to(childs), mails_to(MAY) ]
    post "/api/v1/sessions", params: { email: MAY, password: "tennis-on-sunday" }, as: :json
    assert_response :created
    assert_equal "parent", SecurityEvent.find_by!(user: lisa, kind: "password_changed").way
  end

  test "the address the login had is told once, without the parent's own" do
    childs = lisa.email
    sign_in_on_the_web
    code = code_to
    perform_enqueued_jobs { answer(code) }
    assert_equal [ "A parent took over your HiCoach account" ], mails_to(childs)
    text = ActionMailer::Base.deliveries.last.text_part.body.to_s
    assert_match(/\AHi Lisa,/, text)
    assert_not_includes text, MAY
  end

  test "a parent who made the login with the child's birthday keeps their own address" do
    sign_in_on_the_web
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: lisa.email }, as: :json }
    forgotten = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]
    code = code_to(lisa.email)
    perform_enqueued_jobs { answer(code) }
    assert_equal [ "May Moh", "lisa.moh@example.sg", false ], lisa.reload.slice(:name, :email, :parent_needed).values
    assert_equal [ "Your code to set a new HiCoach password", "Your code to take over your child's HiCoach account" ], mails_to("lisa.moh@example.sg")
    # A code the child asked for before opens nothing.
    post "/api/v1/password_resets/finish", params: { email: lisa.email, code: forgotten, password: "childs-new-one" }, as: :json
    assert_equal "invalid_code", response.parsed_body.dig("error", "code")
  end

  test "somebody who signs up with the parent's email in the same moment has it" do
    phone = auth(:lisa)
    code = code_to(phone: phone)
    User.create!(email: MAY, name: "May", roles: [])
    # The look for an account came just before.
    Identity::Access.stub(:found, User.none) { answer_in_the_app(code, phone) }
    assert_equal "email_taken", response.parsed_body.dig("error", "code")
    assert lisa.reload.parent_needed
  end

  test "a login with only Google or Apple gets a password, and the parent's own Google account opens it" do
    phone = auth(:lisa)
    lisa.update_columns(encrypted_password: "", google_uid: "g-lisa")
    get "/api/v1/me", headers: phone
    assert_equal "8 characters or more.", response.parsed_body.dig("user", "parent_question", "new_password")

    answer_in_the_app(code_to("may.moh@gmail.com", phone: phone), phone, email: "may.moh@gmail.com")
    assert_equal "This is May Moh's account now, and everyone is signed out. Sign in with may.moh@gmail.com and the new password to go on.",
                 response.parsed_body["notice"]
    get "/api/v1/me", headers: phone
    assert_response :unauthorized
    assert_equal lisa, Identity::SocialLogin.google({ uid: "g-may", email: "may.moh@gmail.com", name: "May" })
  end

  test "a wrong code changes nothing, and five of them burn the right one" do
    sign_in_on_the_web
    code = code_to
    wrong = code == "12345678" ? "87654321" : "12345678"
    5.times do
      answer(wrong)
      follow_redirect!
      assert_select "#parent-error", EmailCodes::WRONG
      assert_select "input[name=code][value]:not([value=''])", 0
    end
    answer(code)
    assert lisa.reload.parent_needed
    assert_equal "lisa.moh@example.sg", lisa.email
  end

  test "a code for one address isn't one for another, nor is a forgotten-password code" do
    phone = auth(:lisa)
    code = code_to(phone: phone)
    answer_in_the_app(code, phone, email: "someone.else@example.sg")
    assert_equal "invalid_code", response.parsed_body.dig("error", "code")
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: lisa.email }, as: :json }
    answer_in_the_app(ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/], phone, email: lisa.email)
    assert_equal "invalid_code", response.parsed_body.dig("error", "code")
    assert lisa.reload.parent_needed
  end

  test "an email that has an account is said to only after its code, and another one can be typed" do
    priya = users(:priya)
    sign_in_on_the_web
    code = code_to(priya.email)
    follow_redirect!
    assert_select "#parent-error", 0
    answer(code)
    follow_redirect!
    assert_select "#parent-error", "There is already a HiCoach account with that email. Use another email of yours, or message HiCoach."
    assert_select "input[type=email][name=email]"
    assert_equal [ true, "Priya Lim" ], [ lisa.reload.parent_needed, priya.reload.name ]

    # Nobody is emailed about an account they closed, so no code goes there.
    ActionMailer::Base.deliveries.clear
    priya.update_columns(closed_at: Time.current)
    assert_nil code_to(priya.email)
  end

  test "the email can be changed or asked for again, and what isn't one is refused" do
    sign_in_on_the_web
    [ "", "may", "may@moh" ].each do |typed|
      assert_no_enqueued_jobs(only: ParentEmailCodeJob) { post "/account/parent/code", params: { email: typed, return_to: "/home" } }
      follow_redirect!
      assert_select "#parent-error", "Type your own email address, like may@example.com."
      assert_select "input[name=email][value=?]", typed
    end
    first = code_to
    post "/account/parent/code", params: { email: MAY, again: "1", return_to: "/lessons" }
    assert_redirected_to "/lessons"
    follow_redirect!
    assert_select ".web-notice", "A new code is on its way. Only the newest code works."
    perform_enqueued_jobs
    answer(first)
    assert lisa.reload.parent_needed

    delete "/account/parent/code", params: { return_to: "/home" }
    follow_redirect!
    assert_select "input[name=email]"
    assert_select "input[name=code]", 0
  end

  test "an address nobody can reach gets no email, and email that is off says so" do
    phone = auth(:lisa)
    assert_nil code_to("ann@app-review.example", phone: phone)
    assert_response :accepted
    Emails.stub(:on?, false) do
      assert_no_enqueued_jobs(only: ParentEmailCodeJob) { post "/api/v1/me/parent/code", params: { email: MAY }, headers: phone, as: :json }
    end
    assert_equal [ "email_off", Identity::ParentTakesOver::NO_EMAIL ], response.parsed_body["error"].values_at("code", "message")
  end

  test "one login gets ten codes a day, whatever addresses it types" do
    phone = auth(:lisa)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      10.times do |n|
        post "/api/v1/me/parent/code", params: { email: "may#{n}@example.sg" }, headers: phone, as: :json
        assert_response :accepted
      end
      assert_no_enqueued_jobs(only: ParentEmailCodeJob) { post "/api/v1/me/parent/code", params: { email: MAY }, headers: phone, as: :json }
    end
    assert_equal [ 429, "too_many_tries", EmailCodeLimits::FOR_LOGIN ], [ response.status, *response.parsed_body["error"].values_at("code", "message") ]
  end

  test "without the tick, a name or a new password nothing changes, the page says why, and the code still works" do
    sign_in_on_the_web
    code = code_to
    { { adult: nil } => "Tick that you're the parent and 18 or over.", { name: " " } => User::NAME_ASK,
      { password: "short" } => "Use a password of 8 characters or more.",
      { password: "correct-horse" } => "Choose a password that isn't the old one." }.each do |sent, said|
      answer(code, **sent)
      assert_redirected_to "/home"
      follow_redirect!
      assert_select "#parent-error", said
      assert_select "input[name=code][value=?]", code
      assert_select "input[name=name][value=?]", sent.fetch(:name, "May Moh")
      assert lisa.reload.parent_needed
      assert_equal "Lisa Moh", lisa.name
    end
    answer(code)
    assert_not lisa.reload.parent_needed
  end

  test "the old password typed with the right code is one of the code's five tries" do
    phone = auth(:lisa)
    code = code_to(phone: phone)
    said = Array.new(6) do
      answer_in_the_app(code, phone, password: "correct-horse")
      response.parsed_body.dig("error", "code")
    end
    assert_equal [ "invalid_password" ] * 5 + [ "invalid_code" ], said
    assert lisa.reload.parent_needed
  end

  test "a login with nothing to take over uses up none of an address's five codes a day" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      other = auth(:daniel)
      6.times do
        post "/api/v1/me/parent/code", params: { email: MAY }, headers: other, as: :json
        assert_response :accepted
      end
      assert code_to(phone: auth(:lisa))
    end
  end

  test "a Google Calendar of the child's is let go, and one under the parent's email stays" do
    child, parent = [ "lisa.moh@example.sg", MAY.upcase ].map do |account|
      CalendarConnection.create!(user: lisa, provider: "google", google_account: account, access_token: "t", refresh_token: "r-#{account}",
                                 token_expires_at: 1.hour.from_now)
    end
    phone = auth(:lisa)
    answer_in_the_app(code_to(phone: phone), phone)
    assert_equal [ parent ], lisa.reload.calendar_connections.to_a
    assert_not CalendarConnection.exists?(child.id)
  end

  test "the app reads the question with the person and sends the answer" do
    child = own_learner
    phone = auth(:lisa)
    get "/api/v1/me", headers: phone
    question = response.parsed_body.dig("user", "parent_question")
    assert_equal "8 characters or more. The old one stops working.", question["new_password"]
    assert_equal "I'm Lisa Moh's parent, and I'm 18 or over", question["tick"]
    assert_equal WhatsappNumber.hicoach_url, question.dig("help", "url")

    { { adult: "yes", password: "tennis-on-sunday" } => "parent_tick", { adult: true } => "invalid_password",
      { adult: true, password: "correct-horse" } => "invalid_code" }.each do |sent, code|
      post "/api/v1/me/parent", params: { email: MAY, code: "12345678", name: "May Moh", **sent }, headers: phone, as: :json
      assert_equal code, response.parsed_body.dig("error", "code")
      assert_equal lisa.id, child.reload.user_id
    end

    code = code_to(phone: phone)
    assert_equal({ "sent_to" => MAY, "code_digits" => 8, "code_lasts_minutes" => 15 }, response.parsed_body)
    send_it = -> { answer_in_the_app(code, phone) }
    send_it.call
    assert_response :ok
    assert_equal "This is May Moh's account now, and everyone is signed out. Sign in with may.moh@example.sg and the new password to go on.", response.parsed_body["notice"]
    assert_nil response.parsed_body.dig("user", "parent_question")
    assert_equal [ "student" ], response.parsed_body.dig("user", "sides")
    # Sent twice, as from a slow phone: the second is signed out already.
    send_it.call
    assert_response :unauthorized
    assert_equal 1, GuardianLink.where(learner: child).count
  end

  test "every signed-in page of hicoach.app asks for the parent first, and nothing pressed there is done" do
    sign_in_on_the_web
    pages = %w[/home /lessons /account /account/close /account/password /account/name /account/calendar /account/children
               /account/payments /explore /messages /daniel-reyes]
    pages.each do |page|
      get page
      assert_response :ok, page
      assert_select "h1", { text: "This becomes a parent's account" }, page
      assert_select "form[action='/account/parent/code'] input[name=return_to][value='#{page}']", 1, page
    end

    before = lisa.reload.attributes.except("last_seen_at", "updated_at")
    { "/account/close" => { confirm: "CLOSE" }, "/account/password" => { current_password: "correct-horse", password: "tennis-on-sunday" },
      "/account/name" => { name: "Somebody Else" }, "/account/whatsapp" => { whatsapp_number: "9999 1234" } }.each do |path, sent|
      post path, params: sent
      assert_redirected_to "/home", path
    end
    assert_equal before, lisa.reload.attributes.except("last_seen_at", "updated_at")

    delete "/auth", params: { return_to: "/home" }
    get "/home"
    assert_select ".web-sign-in"
  end

  test "the app's API refuses everything else until a parent has answered, and signing out works" do
    phone = auth(:lisa)
    asked = [ -> { get "/api/v1/student/home", headers: phone }, -> { get "/api/v1/student/account_closure", headers: phone },
              -> { post "/api/v1/student/account_closure", params: { confirm: "CLOSE" }, headers: phone, as: :json },
              -> { post "/api/v1/me/password", params: { current_password: "correct-horse", password: "tennis-on-sunday" }, headers: phone, as: :json },
              -> { patch "/api/v1/me", params: { name: "Somebody Else" }, headers: phone, as: :json },
              -> { post "/api/v1/coach/profile", params: {}, headers: phone, as: :json }, -> { post "/api/v1/live_ticket", headers: phone } ]
    asked.each do |ask|
      ask.call
      assert_equal [ 403, "parent_needed", Identity::ParentTakesOver::FIRST ], [ response.status, *response.parsed_body["error"].values_at("code", "message") ]
    end
    assert_equal [ "Lisa Moh", nil, true ], [ lisa.reload.name, lisa.closed_at, lisa.valid_password?("correct-horse") ]

    delete "/api/v1/sessions", headers: phone
    assert_response :success
    get "/api/v1/me", headers: phone
    assert_response :unauthorized
  end

  test "signed out everywhere as the parent presses: the page and the app say so, and nothing changed" do
    redeem = EmailCodes.method(:redeem)
    # Staff or another phone are in between: the request is on its way, the login isn't locked yet.
    signs_out = lambda do |email, code, purpose:|
      Identity::SignOutEverywhere.call(User.find(lisa.id), now: Time.current) if purpose == Identity::ParentTakesOver::PURPOSE
      redeem.call(email, code, purpose: purpose)
    end
    sign_in_on_the_web
    code = code_to
    EmailCodes.stub(:redeem, signs_out) { answer(code) }
    follow_redirect!
    assert_select ".web-sign-in"
    assert_select "[role=alert]", Identity::ParentTakesOver::SIGNED_OUT

    travel 2.minutes
    phone = auth(:lisa)
    code = code_to(phone: phone)
    EmailCodes.stub(:redeem, signs_out) { answer_in_the_app(code, phone) }
    assert_response :forbidden
    assert_equal Identity::ParentTakesOver::SIGNED_OUT, response.parsed_body.dig("error", "message")
    get "/api/v1/me", headers: phone
    assert_response :unauthorized
    assert_equal [ "Lisa Moh", true ], lisa.reload.slice(:name, :parent_needed).values
  end

  test "a student moved without a name is called the student" do
    lisa.update!(name: "lisa.moh", name_needed: true)
    phone = auth(:lisa)
    get "/api/v1/me", headers: phone
    question = response.parsed_body.dig("user", "parent_question")
    assert_equal "I'm the student's parent, and I'm 18 or over", question["tick"]
    assert_not_includes question.to_s, "lisa.moh"
    answer_in_the_app(code_to(phone: phone), phone)
    assert_includes response.parsed_body["notice"], 'Then give your child their name, under "Your children".'
  end

  test "someone who isn't marked can't be taken over" do
    lisa.update!(parent_needed: false)
    child = own_learner
    phone = auth(:lisa)
    assert_nil code_to(phone: phone)
    answer_in_the_app("12345678", phone)
    assert_response :success, "nothing to do, not a wrong code"
    assert_nil response.parsed_body["notice"]
    assert_equal [ "Lisa Moh", lisa.id ], [ lisa.reload.name, child.reload.user_id ]
    assert lisa.valid_password?("correct-horse")
    get "/api/v1/me", headers: phone
    assert_response :ok
  end

  test "staff stop the question for someone who is 18 or over" do
    sign_in_staff
    get "/admin/students/#{lisa.id}"
    assert_select "section#parent form[data-ask^='Is Lisa Moh 18 or over?']"
    assert_select "#parent h2", "Under 18 in the old app"
    # Pressed twice, it is kept once.
    2.times { delete "/admin/students/#{lisa.id}/parent_question" }
    assert_not lisa.reload.parent_needed
    assert_equal [ "Said that Lisa Moh is 18 or over" ], StaffAction.pluck(:words)
    get "/admin/students/#{lisa.id}"
    assert_select "#parent", 0
  end

  test "asked on a page of hers, a new code, another email and a refusal all stay on that page" do
    sign_in_on_the_web
    page = "/account/holidays"
    send_form = lambda do |button, **typed|
      form = css_select("main form").find { _1.at_css("button").text.squish == button }
      hidden = form.css("input[type=hidden]").reject { _1["name"] == "authenticity_token" }.to_h { [ _1["name"].to_sym, _1["value"] ] }
      post form["action"], params: { **hidden, **typed }
      assert_redirected_to page, button
      follow_redirect!
    end
    get page
    send_form.("Email me a code", email: MAY)
    assert_enqueued_with(job: ParentEmailCodeJob) { send_form.("Send a new code") }
    assert_select ".web-lines strong", MAY
    send_form.("Continue", code: "1", name: "May Moh", adult: "1", password: "tennis-on-sunday")
    assert_select "#parent-error", EmailCodes::WRONG
    send_form.("Use another email")
    assert_select "input[name=email]"
  end
end
