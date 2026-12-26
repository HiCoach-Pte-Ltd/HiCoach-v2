require "test_helper"
require_relative "admin_test_helper"

# "Are you sure?" on the staff panel (admin/shared/_ask): a form carries its question in data-ask, and {name} in it stands
# for what the form's box of that name says when the button is pressed.
class AdminQuestionsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  test "the oldest version is asked about with the version typed and the phones it stops, and otherwise when none is" do
    { lisa: "2.0.0 (41)", priya: "2.0.0 (42)", daniel: "2.1.0 (50)" }.each { |who, version| give_phone(users(who), platform: "ios").update!(app_version: version) }
    get "/admin/app_versions"
    form = css_select("form[action='/admin/app_versions/ios']").sole
    assert_equal "Change the oldest version allowed for iPhones to {version}?\n\niPhones signed in now: 3\nWith {version} or newer: [newer]\n" \
                 "Stopped until they update: [older]\n\nPress Save only if {version} is in the App Store for everyone.", form["data-ask"]
    assert_equal({ "2.1.0" => 1, "2.0.0" => 2 }, JSON.parse(form["data-phones"]))
    assert_includes css_select("form[action='/admin/app_versions/android']").sole["data-ask"], "is in Google Play for everyone."
    assert_equal "Let iPhones on every version use HiCoach?", form["data-ask-empty"]
    assert_boxes_named
  end

  test "a line in the app is asked about with its words, and shown as it is typed" do
    get "/admin/app_versions"
    assert_equal "Show this on top of every screen on iPhones?\n\n{words}", css_select("form[action='/admin/app_versions/ios/notice']").sole["data-ask"]
    assert_equal %w[preview-ios preview-android], css_select("textarea[data-shown-in]").pluck("data-shown-in")
    assert_select "#preview-ios", count: 1
    assert_select "#preview-android", count: 1
  end

  test "a merge is asked about with the sport chosen, also for a name with an apostrophe" do
    kids = Sport.create!(name: "Kids' tennis")
    get "/admin/sports"
    assert_equal "Merge Kids' tennis into {into_id}? Kids' tennis will be gone. It can't be undone.", css_select("form[action='/admin/sports/#{kids.id}/merge']").sole["data-ask"]
    assert_boxes_named
  end

  test "a promo code is asked about with its discount and limits, and says where it has none" do
    sign_in_approver
    get "/admin/promo_codes"
    asked = css_select("form[action='/admin/promo_codes']").sole["data-ask"]
    assert_includes asked, "HiCoach pays the discount.\n\n{kind}: {value}\n"
    assert_includes asked, "On a weekly lesson: {weekly}\nNumber of weeks (only for a set number): {weeks|none}\n"
    assert_includes asked, "Coaches: {coaches|every coach}\nMost uses: {max_uses|no limit}\nLast day: {ends_on|no last day}\nCheck the sports, days and times on the form too.\n"
    assert_includes asked, "The word {code} can't be used for another HiCoach code after that."
    assert_boxes_named
  end

  test "moving a coach's sport starts with none picked, and is asked about with what is booked on it" do
    travel_to t("2026-12-12 08:45")
    sign_in_staff
    Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 9000)
    get admin_coach_path(coach_profiles(:daniel))
    form = css_select("form[action='#{admin_coach_sport_path(coach_profiles(:daniel), sports(:tennis))}']").sole
    assert_equal "Pick a sport", form.at_css("select[required] option").text
    assert_equal "", form.at_css("select option")["value"]
    assert_match(/\AMove Daniel Reyes's Tennis listing to \{to_sport_id\}\? \d+ lessons to come and \d+ weekly lessons move with it\. Packages and unused credit for it move too\. You can move it back\.\z/, form["data-ask"])
    assert_boxes_named
  end

  test "a message as HiCoach is asked about with who reads it" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    get admin_chat_path(chat)
    assert_equal "Send this as HiCoach? #{chat.coach_profile.user.name} and #{chat.person.name} both read it, and it can't be taken back.",
                 css_select("form[action='#{admin_chat_messages_path(chat)}']").sole["data-ask"]
  end

  test "every page of the panel carries the script that asks" do
    get "/admin/sports"
    assert_select "script", text: /getAttribute\("data-ask"\)/, count: 1
  end

  private

  # A question naming a box its form doesn't have would show staff "{version}".
  def assert_boxes_named
    css_select("form[data-ask]").each do |form|
      form["data-ask"].scan(/\{(\w+)[|}]/).flatten.each { |name| assert form.at_css("[name='#{name}']"), "#{form["action"]} has no box #{name}" }
    end
  end
end
