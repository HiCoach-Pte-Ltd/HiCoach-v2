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
    post "/account/parent", params: { name: " May  Moh ", adult: "1", return_to: "/home" }
    assert_redirected_to "/home"
    assert_equal before, money.call, "lessons, credit, the card and the chats stay as they are"

    assert_equal [ "May Moh", false ], lisa.reload.slice(:name, :parent_needed).values
    assert_includes lisa.roles, "parent"
    assert_not_includes lisa.roles, "student"
    assert_equal [ nil, "Lisa Moh", [ lisa ] ], [ child.reload.user_id, child.name, ParentLinks.parents(child) ]
    assert_includes Children.acting_for(lisa), child
    get "/home"
    assert_select "h1", { text: "This becomes a parent's account", count: 0 }
  end

  test "without the tick or a name nothing changes, and the page says why" do
    sign_in_on_the_web
    { { name: "May Moh" } => "Tick that you're the parent and 18 or over.", { name: " ", adult: "1" } => User::NAME_ASK }.each do |sent, why|
      post "/account/parent", params: { **sent, return_to: "/home" }
      follow_redirect!
      assert_select "#parent-error", why
      assert lisa.reload.parent_needed
      assert_equal "Lisa Moh", lisa.name
    end
  end

  test "the app reads the question with the person and sends the answer" do
    child = own_learner
    get "/api/v1/me", headers: auth(:lisa)
    question = response.parsed_body.dig("user", "parent_question")
    assert_equal "I'm Lisa Moh's parent, and I'm 18 or over", question["tick"]
    assert_equal WhatsappNumber.hicoach_url, question.dig("help", "url")

    post "/api/v1/me/parent", params: { name: "May Moh", adult: "yes" }, headers: auth(:lisa), as: :json
    assert_equal "parent_tick", response.parsed_body.dig("error", "code")
    assert_equal lisa.id, child.reload.user_id

    # Sent twice, as from a slow phone: the second changes nothing.
    2.times do
      post "/api/v1/me/parent", params: { name: "May Moh", adult: true }, headers: auth(:lisa), as: :json
      assert_response :ok
      assert_nil response.parsed_body.dig("user", "parent_question")
      assert_equal [ "student" ], response.parsed_body.dig("user", "sides")
    end
    assert_equal 1, GuardianLink.where(learner: child).count
  end

  test "someone who isn't marked can't be taken over" do
    lisa.update!(parent_needed: false)
    child = own_learner
    post "/api/v1/me/parent", params: { name: "May Moh", adult: true }, headers: auth(:lisa), as: :json
    assert_equal [ "Lisa Moh", lisa.id ], [ lisa.reload.name, child.reload.user_id ]
  end

  test "staff stop the question for someone who is 18 or over" do
    sign_in_staff
    get "/admin/students/#{lisa.id}"
    assert_select "#parent h2", "Under 18 in the old app"
    # Pressed twice, it is kept once.
    2.times { delete "/admin/students/#{lisa.id}/parent_question" }
    assert_not lisa.reload.parent_needed
    assert_equal [ "Said that Lisa Moh is 18 or over" ], StaffAction.pluck(:words)
    get "/admin/students/#{lisa.id}"
    assert_select "#parent", 0
  end
end
