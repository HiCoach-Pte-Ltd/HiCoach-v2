require "test_helper"
require "integration/admin/admin_test_helper"

# One of the old app's students under 18 signs in with their own login: a parent takes it over (spec, "Sign-in").
# Lisa stands for the student here; her lessons with Daniel, credit and card are the fixtures'.
class ParentTakesOverTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup do
    users(:lisa).update!(parent_needed: true, whatsapp_number: "+6591234567")
    travel_to(t("2026-12-12 08:45"))
  end

  def lisa = users(:lisa)

  def own_learner = @own_learner ||= Learner.find_or_create_by!(user: lisa) { _1.name = lisa.name }

  def sign_in_on_the_web
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
  end

  test "hicoach.app asks for a parent before the page, and the student becomes a child under the login" do
    child = own_learner
    sign_in_on_the_web
    get "/home"
    assert_select "h1", "This becomes a parent's account"
    assert_select "label", "I'm Lisa Moh's parent, and I'm 18 or over"
    assert_select "a[href='#{WhatsappNumber.hicoach_url}']", "Message HiCoach"

    money = -> { [ Lesson, CreditBatch, PaymentCard, CoachStudent, Conversation ].map { |model| model.order(:id).map(&:attributes) } }
    before = money.call
    post "/account/parent", params: { name: " May  Moh ", adult: "1", password: "tennis-on-sunday", return_to: "/home" }
    assert_redirected_to "/home"
    assert_equal before, money.call, "lessons, credit, the card and the chats stay as they are"

    assert_equal [ "May Moh", false ], lisa.reload.slice(:name, :parent_needed).values
    assert_includes lisa.roles, "parent"
    assert_not_includes lisa.roles, "student"
    assert_equal [ nil, "Lisa Moh", [ lisa ] ], [ child.reload.user_id, child.name, ParentLinks.parents(child) ]
    assert_includes Children.acting_for(lisa), child

    # Signed out here too, and told how to go on.
    follow_redirect!
    assert_select ".web-notice", "This is May Moh's account now, and everyone is signed out. Sign in with the new password to go on."
    assert_select ".web-sign-in"
    post "/auth/password", params: { email: lisa.email, password: "tennis-on-sunday", return_to: "/home" }
    get "/home"
    assert_select ".web-sign-in", 0
    assert_select "h1", { text: "This becomes a parent's account", count: 0 }
  end

  test "the child's old password and open sign-ins stop working at that moment" do
    sign_in_on_the_web
    childs_phone = auth(:lisa)
    childs_browser = open_session
    childs_browser.post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }

    assert_enqueued_email_with CodeMailer, :password_changed, args: [ lisa, { with_code: false } ] do
      post "/account/parent", params: { name: "May Moh", adult: "1", password: "tennis-on-sunday", return_to: "/home" }
    end

    get "/api/v1/me", headers: childs_phone
    assert_response :unauthorized
    childs_browser.get "/home"
    assert_includes childs_browser.response.body, "web-sign-in"
    post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    assert_response :unauthorized
    post "/api/v1/sessions", params: { email: lisa.email, password: "tennis-on-sunday" }, as: :json
    assert_response :created
    assert_equal "parent", SecurityEvent.find_by!(user: lisa, kind: "password_changed").way
  end

  test "a login with only Google or Apple is asked for no password, and is signed out all the same" do
    phone = auth(:lisa)
    lisa.update_columns(encrypted_password: "", google_uid: "g-lisa")
    get "/api/v1/me", headers: phone
    assert_nil response.parsed_body.dig("user", "parent_question", "new_password")

    assert_no_enqueued_emails { post "/api/v1/me/parent", params: { name: "May Moh", adult: true }, headers: phone, as: :json }
    assert_equal "This is May Moh's account now, and everyone is signed out. Sign in again to go on.", response.parsed_body["notice"]
    assert_equal "", lisa.reload.encrypted_password
    get "/api/v1/me", headers: phone
    assert_response :unauthorized
  end

  test "without the tick, a name or a new password nothing changes, and the page says why" do
    sign_in_on_the_web
    { { name: "May Moh" } => "Tick that you're the parent and 18 or over.", { name: " ", adult: "1" } => User::NAME_ASK,
      { name: "May Moh", adult: "1", password: "short" } => "Use a password of 8 characters or more.",
      { name: "May Moh", adult: "1", password: "correct-horse" } => "Choose a password that isn't the old one." }.each do |sent, why|
      post "/account/parent", params: { **sent, return_to: "/home" }
      follow_redirect!
      assert_select "#parent-error", why
      assert lisa.reload.parent_needed
      assert_equal "Lisa Moh", lisa.name
    end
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
      { adult: true, password: "correct-horse" } => "invalid_password" }.each do |sent, code|
      post "/api/v1/me/parent", params: { name: "May Moh", **sent }, headers: phone, as: :json
      assert_equal code, response.parsed_body.dig("error", "code")
      assert_equal lisa.id, child.reload.user_id
    end

    send_it = -> { post "/api/v1/me/parent", params: { name: "May Moh", adult: true, password: "tennis-on-sunday" }, headers: phone, as: :json }
    send_it.call
    assert_response :ok
    assert_equal "This is May Moh's account now, and everyone is signed out. Sign in with the new password to go on.", response.parsed_body["notice"]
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
      assert_select "form[action='/account/parent'] input[name=return_to][value='#{page}']", 1, page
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

  test "a student moved without a name is called the student" do
    lisa.update!(name: "lisa.moh", name_needed: true)
    phone = auth(:lisa)
    get "/api/v1/me", headers: phone
    question = response.parsed_body.dig("user", "parent_question")
    assert_equal "I'm the student's parent, and I'm 18 or over", question["tick"]
    assert_not_includes question.to_s, "lisa.moh"
    post "/api/v1/me/parent", params: { name: "May Moh", adult: true, password: "tennis-on-sunday" }, headers: phone, as: :json
    assert_includes response.parsed_body["notice"], 'Then give your child their name, under "Your children".'
  end

  test "someone who isn't marked can't be taken over" do
    lisa.update!(parent_needed: false)
    child = own_learner
    phone = auth(:lisa)
    post "/api/v1/me/parent", params: { name: "May Moh", adult: true, password: "tennis-on-sunday" }, headers: phone, as: :json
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
end
