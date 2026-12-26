require "test_helper"
require_relative "admin_test_helper"

# Switching a whole account off and on again from a person's page in the admin panel (spec,
# "Accounts that are switched off"), and a staff member whose own account is switched off.
class AdminAccountSwitchesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActionCable::TestHelper

  SENTENCE = "This account has been switched off. Write to hello@hicoach.app if you think this is a mistake.".freeze

  def lisa = users(:lisa)
  def daniel = users(:daniel)
  def page = CGI.unescapeHTML(response.body)
  def off?(user) = Identity::Access.refused?(user.reload)

  test "signed out, switching off asks to sign in and changes nothing" do
    post admin_account_switch_path(lisa), params: { reason: "Asked to be shut out" }
    assert_redirected_to admin_sign_in_path
    assert_not off?(lisa)
  end

  test "someone the app doesn't tell is told in WhatsApp, or by email while HiCoach has no number of theirs" do
    sign_in_approver
    read = lambda do |number|
      [ lisa, daniel ].each { _1.update!(whatsapp_number: number) }
      [ admin_student_path(lisa), admin_coach_path(daniel.coach_profile) ].sum("") { |path| get(path); page.squish }
    end
    # Each page's Account section twice (a lost phone, and switching off) and its Name, Lisa's Booking and Daniel's "Remove this coach".
    [ [ "+6591234567", "in WhatsApp", "by email" ], [ nil, "by email", "in WhatsApp" ] ].each do |number, how, not_how|
      words = read.call(number)
      assert_equal 8, words.scan("tell them #{how}.").size, how
      assert_not_includes words, "tell them #{not_how}"
    end
    BookingStop.create!(user: lisa, stopped_by: users(:daniel), reason: "Two card disputes", stopped_at: Time.current)
    post admin_account_switch_path(lisa), params: { reason: "Asked to be shut out" }
    get admin_student_path(lisa)
    assert_equal 2, page.scan("Nobody is told: tell them by email.").size
    # Apple Calendar was on: they are told that it is off once the account is on again, so staff read that.
    AccountSwitch.where(user: lisa).update_all(apple_calendar_was_on: true)
    get admin_student_path(lisa)
    assert_equal 1, page.scan("Nobody is told: tell them by email.").size
    assert_includes page, "Cancelled lessons stay cancelled. HiCoach tells them only that Apple Calendar is off: tell them by email."
  end

  test "a lost phone: Lisa is signed out in the app and in her browser, nothing of hers is cancelled, and she signs in again" do
    phone, browser = Array.new(2) { open_session }
    phone.post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    token = { "Authorization" => "Bearer #{phone.response.parsed_body["token"]}" }
    browser.post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account" }
    signed_in = lambda do
      phone.get "/api/v1/student/account", headers: token
      browser.get "/account/password"
      [ phone.response.status, browser.response.body.include?("Current password") ]
    end
    assert_equal [ 200, true ], signed_in.call
    before = lisa.reload.attributes.except("sign_ins_ended_at", "updated_at")
    lessons = Lesson.order(:id).map(&:attributes)

    sam = sign_in_staff
    get admin_student_path(lisa)
    assert_select "section#account form[action='#{sign_out_admin_account_switch_path(lisa)}'][data-ask] button", "Sign out on every phone"
    assert_no_difference -> { Notification.count } do
      travel_to(t("2026-12-12 10:00")) { post sign_out_admin_account_switch_path(lisa) }
    end
    assert_equal "Lisa Moh is signed out on every phone. Nothing was cancelled.", flash[:notice]

    assert_equal [ 401, false ], signed_in.call
    assert_equal before, lisa.reload.attributes.except("sign_ins_ended_at", "updated_at")
    assert_equal lessons, Lesson.order(:id).map(&:attributes)
    get admin_student_path(lisa)
    assert_select "section#account li", /Signed out on every phone by Sam Staff,\s+Sat 12 Dec 2026, 10:00 am/
    post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    assert_response :success
    assert_equal [ sam ], AccountSwitch.where(user: lisa, action: "signed_out").map(&:staff)
  end

  test "whoever has Apple Calendar on is told that it stops, so the question doesn't say that nobody is told" do
    sign_in_staff
    asks = lambda do |user, path|
      get path
      css_select("form[action='#{sign_out_admin_account_switch_path(user)}']").first["data-ask"].split("Nothing is cancelled. ").last
    end
    lisas = -> { asks.call(lisa, admin_student_path(lisa)) }
    daniels = -> { asks.call(daniel, admin_coach_path(daniel.coach_profile)) }
    assert_match(/\ANobody is told: tell them/, lisas.call)
    assert_match(/\ANobody is told: tell them/, daniels.call)

    [ lisa, daniel ].each { apple_calendar_on(_1) }
    assert_equal "HiCoach emails them that they are signed out.", lisas.call
    assert_equal "Their Apple Calendar stops until they turn it on again, so students can book over their busy times. HiCoach emails them that they are signed out.", daniels.call

    # No email can go to these addresses.
    { lisa => "lisa", daniel => "daniel" }.each { |user, name| user.update!(email: "#{name}#{Emails::REVIEWERS}") }
    assert_match(/\AHiCoach tells them only that Apple Calendar is off: tell them/, lisas.call)
    assert_match(/\ATheir Apple Calendar stops until they turn it on again, so students can book over their busy times\. HiCoach tells them only that: tell them/, daniels.call)
    assert_difference(-> { Notification.where(user: daniel, kind: "calendar_access_lost").count }, 1) { post sign_out_admin_account_switch_path(daniel) }
  end

  def apple_calendar_on(user)
    user.calendar_connections.destroy_all
    PhoneCalendars.turn_on(user.allowlisted_jwts.create!(jti: SecureRandom.uuid, exp: 30.days.from_now), phone_id: "phone-of-#{user.id}", replace: false)
  end

  def press_sign_out(user) = post(sign_out_admin_account_switch_path(user))
  def signed_out_emails(&) = capture_emails { perform_enqueued_jobs(only: SendEmailJob, &) }
  def words_of(mail) = [ mail.text_part, mail.html_part ].map { CGI.unescapeHTML(ActionController::Base.helpers.strip_tags(_1.body.to_s)).squish }

  test "Lisa is emailed once that she was signed out, and not again until she has signed in again, on a phone or in a browser" do
    sign_in_staff
    travel_to t("2026-12-12 10:00")
    lisa.allowlisted_jwts.create!(jti: SecureRandom.uuid, exp: 30.days.from_now)
    mail = signed_out_emails { press_sign_out(lisa) }.sole
    assert_equal [ [ lisa.email ], "You were signed out of HiCoach on every phone" ], [ mail.to, mail.subject ]
    words_of(mail).each do |words|
      assert_includes words, "Hi Lisa, You were signed out of HiCoach on every phone and in every browser on Sat 12 Dec, 10:00 am, Singapore time. " \
                             "Nothing was cancelled. Sign in again to use HiCoach. If you asked for this, there is nothing else to do. " \
                             "If it wasn't you, tell us at once: write to hello@hicoach.app, or message HiCoach on WhatsApp at +65 9737 5966."
      assert_no_match(/staff|Sam/i, words)
    end

    travel 1.minute
    assert_empty signed_out_emails { press_sign_out(lisa) }
    assert_equal 2, AccountSwitch.where(user: lisa, action: "signed_out").count
    travel 1.minute
    open_session { _1.post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account" } }
    travel 1.minute
    assert_equal 1, signed_out_emails { press_sign_out(lisa) }.size
  end

  test "a coach whose Apple Calendar was on reads in the email that students can book over the busy times" do
    sign_in_staff
    stopped = "Your Apple Calendar is off too. Until you sign in and turn it on again on your iPhone, students can book over your busy times."
    [ [ daniel, true ], [ lisa, false ] ].each do |user, said|
      apple_calendar_on(user)
      words_of(signed_out_emails { press_sign_out(user) }.sole).each { |words| assert_equal said, words.include?(stopped), user.name }
    end
  end

  test "nobody is emailed at a made-up address, with emails off, or once the account is shut" do
    sign_in_staff
    signed_in = -> { lisa.allowlisted_jwts.create!(jti: SecureRandom.uuid, exp: 30.days.from_now) }
    signed_in.call
    Emails.stub(:on?, false) { assert_empty signed_out_emails { press_sign_out(lisa) } }
    %i[closed_at switched_off_at].each do |shut|
      signed_in.call
      assert_enqueued_jobs(1, only: SendEmailJob) { press_sign_out(lisa) }
      lisa.update_columns(shut => Time.current)
      assert_empty capture_emails { perform_enqueued_jobs(only: SendEmailJob) }
      assert_empty signed_out_emails { press_sign_out(lisa) }
      lisa.update_columns(shut => nil)
    end
    signed_in.call
    lisa.update!(email: "lisa#{Emails::REVIEWERS}")
    assert_empty signed_out_emails { press_sign_out(lisa) }
  end

  test "a queue that can't take the email signs Lisa out all the same" do
    sign_in_staff
    lisa.allowlisted_jwts.create!(jti: SecureRandom.uuid, exp: 30.days.from_now)
    SignedOutMailer.stub(:signed_out, ->(*, **) { raise "no queue" }) { assert_error_reported(RuntimeError) { press_sign_out(lisa) } }
    assert_equal "Lisa Moh is signed out on every phone. Nothing was cancelled.", flash[:notice]
    assert_empty lisa.allowlisted_jwts.reload
  end

  test "the page says who could still sign in on a lost phone, by how the person signs in" do
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "p#sign-out-does", /Forgot password\?/
    lisa.update_columns(encrypted_password: "", google_uid: "g-lisa")
    get admin_student_path(lisa)
    assert_select "p#sign-out-does", /with the Google or Apple account on it\. Ask them to\s+lock or erase the phone first/
  end

  test "nobody signs themself out here, and a switched-off or closed account is signed out already" do
    sam = sign_in_staff
    Admin::AccountSwitches.off(lisa, reason: "Card fraud", by: sam, now: Time.current)
    daniel.update_columns(closed_at: Time.current)
    { lisa => "Lisa Moh's account is switched off, so it is signed out already.",
      daniel => "Daniel Reyes's account is closed, so it is signed out already." }.each do |user, words|
      post sign_out_admin_account_switch_path(user)
      assert_equal words, flash[:alert]
    end
    error = assert_raises(Admin::Refused) { Admin::AccountSwitches.sign_out(sam, by: sam, now: Time.current) }
    assert_match(/can't sign yourself out/, error.message)
    assert_empty AccountSwitch.where(action: "signed_out")
  end

  test "staff switch Lisa's account off with a reason, her page says since when, and switching on lets her in again" do
    sam = sign_in_staff
    get admin_student_path(lisa)
    assert_select "section#account form[action='#{admin_account_switch_path(lisa)}'][data-ask] input[name=reason][required]", count: 1
    assert_select "section#account button[type=submit]", "Switch off the account"

    travel_to(t("2026-12-12 10:00")) { post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" } }
    assert_redirected_to admin_student_path(lisa, anchor: "account")
    assert_equal "Lisa Moh's account is switched off. This cancelled 3 upcoming lessons and ended 1 weekly lesson.", flash[:notice]
    assert_nil flash[:alert]
    assert off?(lisa)
    assert_empty Notification.where(user: lisa)
    post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    assert_equal [ 403, "account_switched_off" ], [ response.status, response.parsed_body.dig("error", "code") ]

    get admin_student_path(lisa)
    assert_select "h1 .admin-pill-danger", "Switched off"
    assert_includes page, "Switched off since 12 Dec 2026."
    assert_select "p#not-cancelled-yet", count: 0
    assert_select "section#account li", /Switched off by Sam Staff,\s+Sat 12 Dec 2026, 10:00 am: Card fraud reported by her bank/
    assert_select "section#account form[action='#{admin_account_switch_path(lisa)}'][data-ask] input[name=_method][value=delete]", count: 1
    assert_select "section#account button[type=submit]", "Switch on again"

    post admin_account_switch_path(lisa), params: { reason: "Again" }
    assert_equal "Lisa Moh's account is already switched off.", flash[:alert]

    travel_to(t("2026-12-13 09:00")) { delete admin_account_switch_path(lisa) }
    assert_equal "Lisa Moh's account is switched on again.", flash[:notice]
    assert_not off?(lisa)
    post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    assert_response :created
    assert_equal [ [ "switched_off", sam, "Card fraud reported by her bank", t("2026-12-12 10:00") ], [ "switched_on", sam, nil, t("2026-12-13 09:00") ] ],
                 AccountSwitch.where(user: lisa).order(:created_at).map { [ _1.action, _1.staff, _1.note, _1.created_at ] }

    get admin_student_path(lisa)
    assert_select "h1 .admin-pill-danger", count: 0
    assert_select "section#account li", /Switched on again by Sam Staff,\s+Sun 13 Dec 2026, 9:00 am/
    assert_includes page, "Why switch it off?"

    delete admin_account_switch_path(lisa)
    assert_equal "Lisa Moh's account isn't switched off.", flash[:alert]
  end

  # A coach, because nobody else on the staff list has a page to be switched off from (Admin::Students).
  test "a coach who approves payouts is switched off only by another who does" do
    StaffMember.create!(email: "daniel@hicoach.app", user: daniel, approves_payouts: true)
    line = "Daniel Reyes approves payouts, so only someone else who does can switch off this account."
    sign_in_staff
    get admin_coach_path(coach_profiles(:daniel))
    assert_select "section#account p", line
    assert_select "section#account button", "Sign out on every phone"
    assert_select "section#account button", { text: "Switch off the account", count: 0 }
    post sign_out_admin_account_switch_path(daniel)
    assert_equal "Daniel Reyes is signed out on every phone. Nothing was cancelled.", flash[:notice]
    post admin_account_switch_path(daniel), params: { reason: "Left HiCoach" }
    assert_equal line, flash[:alert]
    assert_not off?(daniel)

    sign_in_approver("kim@hicoach.app", name: "Kim Staff")
    get admin_coach_path(coach_profiles(:daniel))
    assert_select "section#account button[type=submit]", "Switch off the account"
    post admin_account_switch_path(daniel), params: { reason: "Left HiCoach" }
    assert off?(daniel)
  end

  test "a coach is switched off from their coach page, and their booking page is then not found" do
    sign_in_staff
    get admin_coach_path(coach_profiles(:daniel))
    assert_select "section#account form[action='#{admin_account_switch_path(daniel)}']", count: 1

    post admin_account_switch_path(daniel), params: { reason: "Left HiCoach" }
    assert_redirected_to admin_coach_path(coach_profiles(:daniel), anchor: "account")
    assert off?(daniel)
    get admin_coach_path(coach_profiles(:daniel))
    assert_select "h1 .admin-pill-danger", "Switched off"
    get "/daniel-reyes"
    assert_response :not_found
  end

  test "switching off needs a reason of a sensible length" do
    sign_in_staff
    post admin_account_switch_path(lisa), params: { reason: "  " }
    assert_equal "Write why Lisa Moh's account is switched off.", flash[:alert]
    post admin_account_switch_path(lisa), params: { reason: "x" * 501 }
    assert_equal "Keep the reason under 500 characters.", flash[:alert]
    assert_not off?(lisa)
    assert_not AccountSwitch.exists?
  end

  test "when a booking can't be cancelled the account is off all the same, and staff read what is left until it is closed" do
    sign_in_staff
    travel_to t("2026-12-12 10:00")
    # One of Lisa's lessons already has a cancellation though it is confirmed, so it can't be cancelled as the others are.
    stuck = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 16:00"), ends_at: t("2026-12-15 17:00"))
    Cancellation.create!(lesson: stuck, reason: "coach", inside_window: false, cancelled_at: Time.current)

    post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" }
    assert_redirected_to admin_student_path(lisa, anchor: "account")
    assert_equal "Lisa Moh's account is switched off. This cancelled 3 upcoming lessons and ended 1 weekly lesson. Some of its bookings couldn't be cancelled just now. " \
                 "HiCoach keeps trying; look again in a few minutes.", flash[:alert]
    assert_nil flash[:notice]
    assert off?(lisa)
    follow_redirect!
    assert_select "section#account p#not-cancelled-yet",
                  "Not cancelled yet: 1 upcoming lesson. HiCoach keeps trying; look again in a few minutes."
    assert_select "section#account button[type=submit]", "Switch on again"

    # A day before the lesson it is cancelled all the same, and the line goes.
    travel_to t("2026-12-14 16:00")
    LapseRequestsJob.perform_now
    assert_equal "account_switched_off", stuck.reload.cancellation.reason
    get admin_student_path(lisa)
    assert_select "p#not-cancelled-yet", count: 0
  end

  test "staff can't switch off their own account, and their own page offers no button" do
    sam = sign_in_staff
    CoachProfile.create!(user: sam, slug: "sam-staff")

    get admin_coach_path(sam.coach_profile)
    assert_select "section#account form", count: 0
    assert_includes page, "This is your own account."

    post admin_account_switch_path(sam), params: { reason: "Testing" }
    assert_equal "You can't switch off your own account.", flash[:alert]
    assert_not off?(sam)
  end

  test "only someone with a page in the panel can be switched off" do
    sign_in_staff
    other = User.create!(email: "kim@hicoach.app", name: "Kim Staff", roles: [ "admin" ])
    StaffMember.create!(email: other.email, user: other)

    post admin_account_switch_path(other), params: { reason: "No page" }
    assert_response :not_found
    assert_not off?(other)
  end

  test "an account that came from the old app switched off says so, and can be switched on" do
    sign_in_staff
    lisa.update_columns(switched_off_at: t("2026-02-01 09:00"))

    get admin_student_path(lisa)
    assert_includes page, "Switched off since 1 Feb 2026."
    assert_includes page, "it came from the old app switched off"

    delete admin_account_switch_path(lisa)
    assert_not off?(lisa)
  end

  test "switching off closes the live connections the person has open" do
    sign_in_staff
    assert_broadcast_on("action_cable/#{lisa.to_gid_param}", type: "disconnect", reconnect: false) do
      post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" }
    end
  end

  test "a staff member whose own account is switched off is out at their next click and can't sign in again" do
    sam = sign_in_staff
    get admin_students_path
    assert_response :ok

    sam.update_columns(switched_off_at: Time.current)
    get admin_students_path
    assert_redirected_to admin_sign_in_path
    post admin_account_switch_path(lisa), params: { reason: "From a switched-off staff login" }
    assert_redirected_to admin_sign_in_path
    assert_not off?(lisa)

    google_sign_in(staff_claims("sam@hicoach.app"))
    assert_equal [ 422, { "error" => SENTENCE } ], [ response.status, response.parsed_body ]
    get admin_students_path
    assert_redirected_to admin_sign_in_path
  end

  test "a staff member switched off and on again signs in afresh: the panel they had open stays shut" do
    sam = sign_in_staff
    get admin_students_path
    assert_response :ok

    Admin::AccountSwitches.off(sam, reason: "Laptop lost", by: users(:marcus), now: Time.current)
    Admin::AccountSwitches.on(sam.reload, by: users(:marcus), now: Time.current)

    get admin_students_path
    assert_redirected_to admin_sign_in_path
    sign_in_staff
    get admin_students_path
    assert_response :ok
  end

  test "switching off from the panel deletes the app sign-ins the person had" do
    sign_in_staff
    post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    token = response.parsed_body["token"]
    assert_equal 1, lisa.allowlisted_jwts.count

    post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" }
    assert_equal 0, lisa.allowlisted_jwts.count
    delete admin_account_switch_path(lisa)

    get "/api/v1/me", headers: { "Authorization" => "Bearer #{token}" }
    assert_equal [ 401, "unauthorized" ], [ response.status, response.parsed_body.dig("error", "code") ]
  end

  test "an older page that said fewer lessons switches nothing off, and says what is booked now; one that said more does" do
    travel_to t("2026-12-12 08:45")
    sign_in_staff
    booked = -> { get(admin_student_path(lisa)) && css_select("section#account input[name=booked]").sole["value"] }
    older = booked.call
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 16:00"), ends_at: t("2026-12-15 17:00"))
    post admin_account_switch_path(lisa), params: { reason: "Fraud", booked: older }
    assert_equal "Nothing was done: more is booked than when you opened this page. This cancels 4 upcoming lessons and ends 1 weekly lesson. " \
                 "Nothing is charged. Check it below, then press again.", flash[:alert]
    assert_not off?(lisa)

    now = booked.call
    Lesson.where(payer: lisa).where("starts_at > ?", Time.current).order(:starts_at).last.update_columns(status: "cancelled")
    post admin_account_switch_path(lisa), params: { reason: "Fraud", booked: now }
    assert_equal "Lisa Moh's account is switched off. This cancelled 3 upcoming lessons and ended 1 weekly lesson.", flash[:notice]
  end

  test "before staff confirm, the card says in counts what switching off cancels, and afterwards that nothing comes back" do
    # Sat 12 Dec 2026, 8:45 am: Lisa pays for Chloe's Saturday lessons, 3 of them still to come.
    travel_to t("2026-12-12 08:45")
    sign_in_staff
    get admin_student_path(lisa)
    assert_select "section#account #switch-off-does", "This cancels 3 upcoming lessons and ends 1 weekly lesson. Nothing is charged."
    assert_select "section#account form[data-ask*=?]", "This cancels 3 upcoming lessons and ends 1 weekly lesson. Nothing is charged. What is cancelled doesn't come back.", count: 1
    assert_not_includes page, "charged as usual"
    assert_includes page, "Anyone on the other side of a cancelled lesson is told in the app."
    get admin_student_path(users(:james_wong))
    assert_select "section#account #switch-off-does", "Nothing is booked, so nothing is cancelled."
    assert_not_includes page, "Anyone on the other side"

    post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" }
    assert_equal "Lisa Moh's account is switched off. This cancelled 3 upcoming lessons and ended 1 weekly lesson.", flash[:notice]
    assert_equal [ "cancelled" ], Lesson.where(payer: lisa).where("starts_at > ?", Time.current).pluck(:status).uniq
    assert_equal "cancelled", recurring_series(:chloe_saturdays).reload.status

    get admin_student_path(lisa)
    assert_includes page.squish, "Switching on again brings nothing back: cancelled lessons stay cancelled, weekly lessons stay ended"
    assert_includes page.squish, "no card of this account is held or charged while it is off"
    assert_select "section#account #switch-off-does", count: 0
    assert_select "table#not-charged", count: 0

    delete admin_account_switch_path(lisa)
    assert_equal "cancelled", recurring_series(:chloe_saturdays).reload.status, "switching on brings nothing back"
    get admin_student_path(lisa)
    assert_select "section#account #switch-off-does", "Nothing is booked, so nothing is cancelled."
  end

  test "a lesson taught and not charged is listed with its amount while the account is off" do
    travel_to t("2026-12-12 08:45")
    sign_in_staff
    sarah = users(:sarah_koh)
    give_card(sarah)
    taught = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
    with_payments do
      post admin_account_switch_path(sarah), params: { reason: "Card fraud reported by her bank" }
      CardChargesJob.perform_now
      get admin_student_path(sarah)
      assert_select "h3#not-charged-title", "Taught, or cancelled late, and not charged"
      assert_select "table#not-charged[aria-labelledby=not-charged-title]", count: 1
      assert_select "table#not-charged tbody tr", count: 1
      assert_select "table#not-charged tbody td", "Lesson taught"
      assert_select "p", "Only staff named to approve payouts can have HiCoach pay the coach."
      assert_select "table#not-charged tbody td", "S$80"
      assert_select "table#not-charged a[href='#{admin_lesson_path(taught)}']", count: 1
      assert_includes page.squish, "Once it is switched on again, HiCoach charges them by itself within a few minutes."

      delete admin_account_switch_path(sarah)
      CardChargesJob.perform_now
      assert_equal "completed", taught.reload.status
    end
  end

  # Chloe's lesson on Sat 12 Dec, 7 to 8 am, S$80 held on Lisa's card. The staff member signed in by
  # sign_in switches Lisa's account off at 8:05 am, before the lesson is charged.
  def taught_for_chloe(sign_in)
    give_card(lisa)
    travel_to t("2026-12-12 06:30")
    taught = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
    CardHoldsJob.perform_now
    travel_to t("2026-12-12 08:05")
    send(sign_in)
    post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" }
    CardChargesJob.perform_now
    taught
  end

  test "a lesson with a report that the coach didn't show up still waiting has no button, and says why" do
    with_payments do
      give_card(lisa)
      travel_to t("2026-12-12 06:30")
      taught = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
      CardHoldsJob.perform_now
      travel_to t("2026-12-12 07:40")
      NoShows::Report.new(lisa, taught, now: Time.current).call
      travel_to t("2026-12-12 08:05")
      sign_in_approver
      post admin_account_switch_path(lisa), params: { reason: "Card fraud reported by her bank" }

      get admin_student_path(lisa)
      assert_select "table#not-charged td", text: /Waiting on a report that the coach didn't show up/
      assert_select "table#not-charged button", count: 0

      post cover_admin_account_switch_path(lisa), params: { lesson_id: taught.id }
      follow_redirect!
      assert_includes page, "A report that the coach didn't show up is waiting for an answer on that lesson."
      assert_empty CoachEarning.where(lesson: taught)
    end
  end

  test "staff named to approve payouts have HiCoach pay Daniel from the list; then the lesson leaves it" do
    with_payments do
      taught = taught_for_chloe(:sign_in_approver)
      get admin_student_path(lisa)
      assert_select "table#not-charged th", "Coach"
      assert_select "table#not-charged form[action='#{cover_admin_account_switch_path(lisa)}'] input[name=lesson_id][value='#{taught.id}']", count: 1
      assert_select "table#not-charged button", "HiCoach pays Daniel"
      confirm = css_select("table#not-charged form").sole["data-ask"]
      assert_includes confirm, "Pay Daniel Reyes S$76.12 from HiCoach for this lesson? Lisa Moh still owes the full S$80. Daniel Reyes is told. It can't be undone."

      post cover_admin_account_switch_path(lisa), params: { lesson_id: taught.id }
      assert_redirected_to admin_student_path(lisa, anchor: "account")
      follow_redirect!
      assert_includes page, "HiCoach has paid Daniel Reyes S$76.12 for the lesson. Lisa Moh still owes S$80."
      assert_select "table#not-charged", count: 0
      assert_equal [ 7612 ], CoachEarning.where(lesson: taught).pluck(:amount_cents)

      # Pressed again from a page loaded before: refused, and nothing more is paid.
      post cover_admin_account_switch_path(lisa), params: { lesson_id: taught.id }
      follow_redirect!
      assert_includes page, "HiCoach has paid the coach for that lesson already."
      assert_equal [ 7612 ], CoachEarning.where(lesson: taught).pluck(:amount_cents)

      # On Unpaid lessons it is owed and covered, and says why.
      get admin_unpaid_lessons_path
      assert_includes page, "not charged while the account was switched off"
      assert_includes page, "Paid by HiCoach (S$76.12): Sam Staff"
    end
  end

  test "staff who don't approve payouts see the list with no button, and can't do it by hand" do
    with_payments do
      taught = taught_for_chloe(:sign_in_staff)
      get admin_student_path(lisa)
      assert_select "table#not-charged tbody tr", count: 1
      assert_select "table#not-charged button", count: 0
      assert_select "table#not-charged th", count: 3

      post cover_admin_account_switch_path(lisa), params: { lesson_id: taught.id }
      follow_redirect!
      assert_includes page, Payments::Unpaid::APPROVERS_ONLY
      assert_empty CoachEarning.where(lesson: taught)
      assert_equal "confirmed", taught.reload.status
    end
  end

  test "a lesson of someone else can't be paid for from Lisa's page" do
    with_payments do
      taught_for_chloe(:sign_in_approver)
      post cover_admin_account_switch_path(lisa), params: { lesson_id: lessons(:marcus_today).id }
      assert_response :not_found
    end
  end
end
