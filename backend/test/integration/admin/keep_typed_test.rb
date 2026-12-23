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
      assert_select "[data-refused]", 1, form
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
end
