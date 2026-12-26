require "test_helper"
require_relative "admin_test_helper"

# A refused form keeps what was typed (admin/shared/_keep_typed), and a step that can't be taken back asks first.
# The script itself runs only in a browser; these hold what it needs from the page: a mark on the refusal, and
# a form at the same address to put the words back in.
class AdminKeepTypedTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  test "a refusal is marked and its form is on the page it goes back to; a page with no refusal isn't marked" do
    coach = coach_profiles(:daniel)
    student = users(:lisa)
    chat = Conversation.create!(coach_profile: coach, person: student)
    credit = CreditBatch.create!(payer: student, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 180,
                                 added_at: Time.current, expires_on: 60.days.from_now.to_date)
    {
      admin_coach_verification_path(coach) => { note: "Saw passport" },
      admin_coach_penalty_points_path(coach) => { note: " " },
      admin_student_booking_stop_path(student) => { reason: " " },
      admin_credit_batch_extension_path(credit) => { expires_on: Time.current.to_date.iso8601, reason: "Away" },
      admin_chat_messages_path(chat) => { text: "a" * (Message::MAX_LENGTH + 1) },
      admin_staff_index_path => { email: "lee@example.com" }
    }.each do |form, typed|
      post form, params: typed
      follow_redirect!
      assert_equal "#{form} ", css_select("[data-refused]").sole["data-form"], "the page puts it beside this form"
      assert_select "form[action='#{form}']", { minimum: 1 }, form
    end

    get admin_staff_index_path
    assert_select "[data-refused]", 0
    assert_select "head script", text: /sessionStorage/, count: 1
  end

  test "extending credit asks first, with whose it is, and says it can't be undone" do
    credit = CreditBatch.create!(payer: users(:lisa), coach_profile: coach_profiles(:daniel), sport: sports(:tennis), source: "package",
                                 minutes: 180, added_at: Time.current, expires_on: 60.days.from_now.to_date)
    get admin_student_path(users(:lisa))
    asks = css_select("form[action='#{admin_credit_batch_extension_path(credit)}']").first["data-ask"]
    assert_includes asks, "Make Lisa Moh's tennis credit with Daniel Reyes last until {expires_on}? "
    assert_includes asks, "it can't be made shorter again."
  end

  # Sends as a page of an earlier session does: with a token that no longer counts.
  def out_of_date
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "with the sign-in gone, a form leads to the sign-in and back to its page, which says nothing was sent" do
    reviews = "http://www.example.com/admin/reviews?view=reported"
    [ -> { out_of_date { post "/admin/staff", params: { email: "lee@hicoach.app" }, headers: { "Referer" => reviews } } },
      -> { post "/admin/staff", params: { email: "lee@hicoach.app" }, headers: { "Referer" => reviews } } ].each do |press|
      delete "/admin/sign_in"
      assert_no_difference(-> { StaffMember.count }) { press.call }
      assert_redirected_to "/admin/sign_in"
      follow_redirect!
      assert_select "[data-refused]", "This page was out of date, so nothing was sent. Sign in, then send it again."
      assert_select "head script", { text: /sessionStorage/, count: 0 }, "what was typed waits in the tab"

      sign_in_staff
      assert_equal "/admin/reviews?view=reported", response.parsed_body["open"]
      get response.parsed_body["open"]
      assert_select "[data-refused]", "This page was out of date, so nothing was sent. Check it, then send it again."
    end
  end

  test "signed in again in another tab, the page opens again; another site is never opened, and signing out says nothing" do
    out_of_date { post "/admin/staff", params: { email: "lee@hicoach.app" }, headers: { "Referer" => "http://www.example.com/admin/staff" } }
    assert_redirected_to "/admin/staff"
    assert_equal "This page was out of date, so nothing was sent. Check it, then send it again.", flash[:alert]

    delete "/admin/sign_in"
    out_of_date { post "/admin/staff", headers: { "Referer" => "https://elsewhere.example/admin" } }
    sign_in_staff
    assert_equal "/admin", response.parsed_body["open"]

    delete "/admin/sign_in"
    out_of_date { delete "/admin/sign_in" }
    assert_redirected_to "/admin/sign_in"
    assert_nil flash[:alert]
    out_of_date { post "/admin/sign_in/google", params: { credential: "token" }, as: :json }
    assert_equal "This page was open too long. Load it again, then sign in.", response.parsed_body["error"]
  end
end
