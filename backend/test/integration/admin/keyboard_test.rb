require "test_helper"
require_relative "admin_test_helper"

# The panel worked with the keyboard. Moving the focus runs only in a browser; these hold what it needs from the page.
class AdminKeyboardTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { sign_in_staff }

  test "the first stop on a page leads past the bar to its content" do
    get "/admin/students"
    assert_equal [ "#main", "Skip to content" ], css_select("body a").first.then { [ _1["href"], _1.text ] }
    assert_select "main#main"
  end

  test "what came of an action, done or refused, can take the focus, and the section it goes back to is on the page" do
    coach = coach_profiles(:daniel)
    { "Seen on a call" => "[data-said][role=status]", " " => "[data-said][role=alert]" }.each do |note, message|
      post admin_coach_penalty_points_path(coach), params: { note: note }
      assert_redirected_to admin_coach_path(coach, anchor: "points")
      follow_redirect!
      assert_select "main #{message}[tabindex='-1']", 1
      assert_select "#points", 1
    end
    get admin_coach_path(coach)
    assert_select "[data-said]", 0
  end

  test "a refusal says which box of which form to put right, and that box is on the page it goes back to" do
    coach = coach_profiles(:daniel)
    lisa = users(:lisa)
    credit = CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 180,
                                 added_at: Time.current, expires_on: 60.days.from_now.to_date)
    sign_in_approver
    day = (Fees::Change.earliest_day + 1.day).iso8601
    code = { code: "SUMMER10", kind: "percent", value: "10", weekly: "every" }
    [ [ admin_coach_verification_path(coach), { note: "Saw a certificate", certificate: "1" }, "id" ],
      [ admin_coach_penalty_points_path(coach), { note: " " }, "note" ],
      [ admin_credit_batch_extension_path(credit), { expires_on: Time.current.to_date.iso8601, reason: "Away" }, "expires_on" ],
      [ admin_staff_index_path, { email: "lee@example.com" }, "email" ],
      [ admin_promo_codes_path, code.merge(value: "0"), "value" ],
      [ admin_promo_codes_path, code.merge(lessons_from: "2099-02-02", lessons_to: "2099-02-01"), "lessons_to" ],
      [ admin_promo_codes_path, code.merge(coaches: "nobody-here"), "coaches" ],
      [ admin_fees_path, { percent: "4", flat: "1", package_flat: "x", package_hour: "0", starts_on: day }, "package_flat" ] ].each do |form, typed, field|
      post form, params: typed
      follow_redirect! if response.redirect?
      assert_select "#refused[data-field='#{field}'][data-form='#{form} ']", 1, "#{form} #{field}"
      assert_select "[name='#{field}']:not([type=hidden])", { minimum: 1 }, "#{form} #{field}"
    end
  end
end
