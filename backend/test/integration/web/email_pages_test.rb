require "test_helper"

# The page behind "I no longer want to receive reminders", hicoach.app/emails/stop/CODE.
class WebEmailPagesTest < ActionDispatch::IntegrationTest
  def marcus = users(:marcus)
  def path = "/emails/stop/#{marcus.generate_token_for(Emails::STOP_PURPOSE)}"

  test "opening the link changes nothing: it asks first, with no sign-in, and is kept private" do
    get path
    assert_response :ok
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_select "h1", "Stop reminder emails?"
    assert_select "form[action='#{path}'] button", "I no longer want to receive reminders"
    assert_select "p", /you need to add a card, or a place opened.*or when credit from the old app is about\s+to expire\./m
    assert_select "p", /you may miss important news: a lesson can be cancelled because its payment\s+didn't go through, or your coach's price can go up, without you hearing about it by email\./
    assert_nil marcus.reload.reminder_emails_stopped_at
  end

  test "the button stops the reminders, and the page offers to turn them back on" do
    travel_to(t("2026-12-12 08:45")) { post path }
    assert_redirected_to path
    assert_equal t("2026-12-12 08:45"), marcus.reload.reminder_emails_stopped_at
    follow_redirect!
    assert_select "h1", "Reminder emails are off"
    assert_select "[role=status]", /We still email you about\s+your sign-in and your account, and about money HiCoach pays back to you\./
    assert_select "p", /When our notification doesn't reach your phone, we also email you if your coach cancels a lesson or class,\s+puts a lesson back on or asks to move it, books a lesson for you, or answers your request or lets it run out\.\s+The same goes when a class doesn't go ahead, or a lesson gets another place or time\./
    assert_select "p", /You may miss important news: a lesson can be cancelled because its payment didn't go through, or\s+your coach's price can go up, without you hearing about it by email\./
    assert_select "form[action='#{path}/undo'] button", "Turn reminders back on"

    # Pressed again (or by the mail app's own button as well), the first time stands.
    travel_to(t("2026-12-13 08:45")) { post path }
    assert_equal t("2026-12-12 08:45"), marcus.reload.reminder_emails_stopped_at

    post "#{path}/undo"
    assert_redirected_to path
    assert_nil marcus.reload.reminder_emails_stopped_at
  end

  test "a code that isn't ours, or one made for something else, is not found and stops nobody" do
    [ "/emails/stop/nonsense", "/emails/stop/#{marcus.signed_id(purpose: :something_else)}" ].each do |wrong|
      get wrong
      assert_response :not_found
      post wrong
      assert_response :not_found
    end
    assert_nil marcus.reload.reminder_emails_stopped_at
  end

  test "the link works while the account keeps the address it was sent to, and then says to open the newest" do
    sent = path
    marcus.update!(email: "Marcus.Tan@example.org")
    get sent
    assert_response :not_found
    assert_select "h1", "This link doesn't work"
    assert_includes response.body, "open the link at the foot of the newest one"
    [ sent, "#{sent}/undo" ].each do |button|
      post button
      assert_response :not_found
    end
    assert_nil marcus.reload.reminder_emails_stopped_at
    post path
    assert marcus.reload.reminder_emails_stopped_at
  end

  test "opened by someone signed in to another account, it says whose emails it is not, and names nobody" do
    other = /not the one you're signed in with/
    get path
    assert_no_match other, CGI.unescapeHTML(response.body)
    users(:lisa).update!(password: "correct-horse")
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    get path
    assert_match other, CGI.unescapeHTML(response.body)
    assert_no_match(/#{marcus.name}|#{Regexp.escape(marcus.email)}/, response.body)
    post path
    follow_redirect!
    assert_match other, CGI.unescapeHTML(response.body)

    get "/emails/stop/nonsense"
    assert_includes response.body, "open the link at the foot of the newest one"
  end
end
