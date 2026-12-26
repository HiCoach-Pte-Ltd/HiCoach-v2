require "test_helper"
require "support/browser_test"
require_relative "admin_test_helper"

# What the staff panel's own scripts do, in a real browser, where money moves: a form is sent once and only after its
# question was answered with yes, and a place that was typed but not picked isn't left out unnoticed. What the server says to
# a page that is out of date is in each page's own tests. Sun 13 Dec 2026, 10 am: Daniel has S$1,399.56 to be paid out, and
# Lisa owes S$80 for a lesson.
class AdminPageScriptsTest < BrowserTest
  include IdsChecked
  setup do
    Coach::Withdraw.new(daniel, now: t("2026-12-12 08:45")).call
    travel_to t("2026-12-13 10:00")
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), status: "completed",
                              starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    @owed = UnpaidCharge.create!(lesson: lesson, payer: users(:lisa), amount_cents: 8000, reason: "issuer_declined")
  end

  def daniel = coach_profiles(:daniel)

  def approver_signed_in
    session = ActionDispatch::Integration::Session.new(Rails.application).extend(AdminTestHelper)
    session.get("/admin/sign_in")
    token = Nokogiri::HTML(session.response.body).at_css("meta[name=csrf-token]")["content"]
    StaffMember.create!(email: "sam@hicoach.app", approves_payouts: true)
    Identity::GoogleToken.stub(:verify, session.staff_claims("sam@hicoach.app")) do
      session.post("/admin/sign_in/google", params: { credential: "token" }, headers: { "X-CSRF-Token" => token }, as: :json)
    end
    take_over(session)
  end

  test "Approve and send, HiCoach pays the coach, and Remove coach: a second Enter and Cancel send nothing, and pressed twice they are sent once" do
    approver_signed_in
    with_payments do
      coach = "/admin/coaches/#{daniel.id}"
      [ [ "/admin/payouts", "/admin/payouts/approve", "Send S$1,399.56 in 1 payout?" ],
        [ "/admin/unpaid_lessons", "/admin/unpaid_lessons/#{@owed.id}/cover", "Daniel Reyes" ],
        [ coach, "#{coach}/removal", "Remove Daniel Reyes?" ] ].each do |address, path, question|
        between.start
        open_page(address)
        form = "form[action='#{path}']"
        find("#{form} [name=reason]").set("Stopped answering") if path.end_with?("removal")
        find("#{form} [type=submit]").send_keys(:enter)
        page.driver.browser.action.send_keys(:enter, :enter).perform
        assert_includes find(".admin-ask p").text, question
        assert evaluate_script("document.activeElement.matches('.admin-ask')"), "the question has the focus"
        # A double click whose second press lands on the question's own button.
        execute_script("document.querySelector('.admin-ask button').dispatchEvent(new MouseEvent('click', { detail: 2 }))")
        find(".admin-ask button", text: "Cancel").click
        assert_no_selector ".admin-ask"
        assert evaluate_script("document.activeElement === arguments[0]", find("#{form} [type=submit]:enabled")), "back on the button"
        assert_equal 0, times_sent("POST #{path}")

        find("#{form} [type=submit]").click
        assert_equal 1, press_twice(".admin-ask .admin-button:not(.admin-button-secondary)", "POST #{path}")
      end
      assert_equal [ 139_956 ], Payout.pluck(:amount_cents)
      assert_equal [ 7612 ], CoachEarning.where(lesson: @owed.lesson).pluck(:amount_cents)
      assert_equal [ 1, 1 ], %w[switched_off removed].map { AccountSwitch.where(user: daniel.user, action: _1).count }
    end
  end

  test "Close HiCoach asks, and asks about the cards too once their box is ticked; closed, only a ticked box asks" do
    approver_signed_in
    open_page("/admin/pauses")
    find("[name=reason]").set("The move")
    click_button "Close HiCoach"
    assert_equal "Close HiCoach now? Nobody can book or buy until you open it again.", find(".admin-ask p").text
    page.driver.browser.action.send_keys(:escape).perform
    find("[name=cards_stopped]").click
    click_button "Close HiCoach"
    assert_match(/\AClose HiCoach now\?.+again\.\n\nHold and charge no card\? /m, find(".admin-ask p").text)
    next_page { within(".admin-ask") { click_button "Close HiCoach" } }
    assert_text "Closed now"

    find("[name=cards_stopped]").set(false)
    next_page { click_button "Save the change" }
    assert_not Paused.cards_stopped?
  end

  test "a search goes to what it found, or to the line that nothing matches; opening the list leaves the focus alone" do
    approver_signed_in
    chat = Conversation.create!(coach_profile: daniel, person: users(:lisa))
    Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Can we move Saturday?", now: Time.current).call
    focused = -> { evaluate_script("document.activeElement.getAttribute('aria-label') || document.activeElement.textContent.trim()") }
    [ [ "/admin/students", "Students", "No student matches “zzz”." ], [ "/admin/coaches", "Coaches", "No coach matches “zzz”." ],
      [ "/admin/lessons", "Lessons", "No lesson or class matches “zzz”." ],
      [ "/admin/chats?view=all", "All chats", "No chat matches “zzz”." ] ].each do |list, name, nothing|
      open_page(list)
      assert evaluate_script("document.activeElement === document.body"), list
      next_page { find("[name=q]").set("zzz").send_keys(:enter) }
      assert_equal nothing, focused.call
      next_page { find("[name=q]").set(name == "Students" ? "lisa" : "daniel").send_keys(:enter) }
      assert_equal "Search results: #{name}", focused.call
      assert_equal 0, evaluate_script("scrollY"), "the search box stays in sight"
    end
  end

  test "a place that was typed and not picked: neither Enter nor the button changes the lesson without it" do
    approver_signed_in
    lesson = lessons(:chloe_dec_19)
    send_it = "#lesson-change > [type=submit]"
    with_places do
      open_page("/admin/lessons/#{lesson.id}/change/new")
      find("[name=minutes]").select("1 h 30 min")
      find("[name=reason]").set("Both agreed in WhatsApp")
      find("#place-input").set("kallang tennis")
      assert_selector "#place-list button"
      find("#place-input").send_keys(:enter)
      find(send_it).click
      assert_equal "Pick a place from the list, or clear this box to keep the place.", evaluate_script("document.getElementById('place-input').validationMessage")
      assert_equal 0, times_sent("POST /admin/lessons/#{lesson.id}/change")

      find("#place-list button").click
      next_page { find(send_it).click }
      assert_text "The lesson is changed."
      assert_equal [ "Kallang Tennis Centre", 90 ], [ lesson.reload.location_name, lesson.duration_minutes ]
    end
  end

  test "an amount given back that is refused is still beside its own lesson, not beside the first one on the list" do
    lessons = [ "2026-12-10 10:00", "2026-12-11 10:00" ].map do |at|
      create_confirmed(learner: :chloe, payer: users(:lisa), paid_in_old_app: true, starts_at: t(at), ends_at: t(at) + 1.hour).tap do |lesson|
        NoShows::Report.new(users(:lisa), lesson, now: t(at) + 20.minutes).call
        NoShows::Answer.new(lesson, agree: true, now: t(at) + 30.minutes, by: users(:daniel)).call
      end
    end
    approver_signed_in
    open_page("/admin/unpaid_lessons")
    amounts = -> { lessons.map { |lesson| find("form:has(input[value='#{lesson.id}']) [name=amount]").value } }
    assert_equal %w[80.00 80.00], amounts.call
    find("form:has(input[value='#{lessons.last.id}']) [name=amount]").set("84,50")
    find("form:has(input[value='#{lessons.last.id}']) button").click
    next_page { find(".admin-ask .admin-button:not(.admin-button-secondary)").click }
    assert_text "Type what you gave back in dollars, like 80 or 80.50."
    assert_equal [ "80.00", "84,50" ], amounts.call
  end

  test "why a parent is removed stays with that parent" do
    chloe = learners(:chloe)
    others = [ %w[tom Tom\ Lee], %w[ann Ann\ Lee] ].map { |login, name| User.create!(email: "#{login}@example.sg", name: name, roles: []) }
    [ users(:lisa), *others ].each { GuardianLink.find_or_create_by!(parent: _1, learner: chloe) }
    approver_signed_in
    open_page("/admin/students/#{users(:lisa).id}")
    ids = all("#people input[name=parent_id]", visible: :all).map(&:value)
    find("form:has(input[value='#{ids.last}']) [name=reason]").set("Court order shown")
    # Signed out and in again in another tab, so this page's token no longer counts.
    execute_script("document.querySelectorAll('[name=authenticity_token]').forEach(function (box) { box.value = 'old'; })")
    find("form:has(input[value='#{ids.last}']) button").click
    next_page { find(".admin-ask .admin-button:not(.admin-button-secondary)").click }
    assert_text "This page was out of date, so nothing was sent."
    assert_equal [ "", "Court order shown" ], ids.map { |id| find("form:has(input[value='#{id}']) [name=reason]").value }
  end

  test "why a parent wasn't removed is said at that parent's own box" do
    others = [ %w[tom Tom\ Lee], %w[ann Ann\ Lee] ].map { |login, name| User.create!(email: "#{login}@example.sg", name: name, roles: []) }
    [ users(:lisa), *others ].each { GuardianLink.find_or_create_by!(parent: _1, learner: learners(:chloe)) }
    approver_signed_in
    open_page("/admin/students/#{users(:lisa).id}")
    last = all("#people input[name=parent_id]", visible: :all).last.value
    find("form:has(input[value='#{last}']) [name=reason]").set("  ")
    find("form:has(input[value='#{last}']) button").click
    next_page { find(".admin-ask .admin-button:not(.admin-button-secondary)").click }
    assert_selector "form:has(input[value='#{last}']) #refused", text: "Write why you're removing this parent."
    assert_equal last, evaluate_script("document.activeElement.form && document.activeElement.form.elements.parent_id.value")
  end

  test "the refund that is ticked is the one that is recorded, also after a page that was out of date" do
    bank = Payments.gateway = Payments::Fake.new
    sarah = users(:sarah_koh)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"), coach_profile: daniel, status: "completed")
    CardPayment.create!(lesson: lesson, payer: sarah, payment_card: give_card(sarah), status: "charged", amount_cents: 9000, charged_cents: 9000,
                        intent_id: "int_1", settled_at: t("2026-12-10 11:05"))
    bank.captured << [ "int_1", 9000 ]
    CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "lesson_charge", amount_cents: 7612, earned_at: t("2026-12-10 11:05"))
    bank.dispute_becomes("dst_1", intent_id: "int_1", stage: "RFI", status: "ACCEPTED", amount_cents: 9000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    travel 31.minutes
    forty, = [ 4000, 500, 1000 ].map { bank.refund_in_web_app("int_1", _1) }
    travel 1.minute
    dispute = CardDispute.sole
    approver_signed_in
    open_page("/admin/disputes/#{dispute.id}/refunds")
    Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ forty ], by: StaffMember.sole.user)
    send_it = lambda do
      find("form[action$='record_refund'] [type=submit]").click
      next_page { find(".admin-ask .admin-button:not(.admin-button-secondary)").click }
    end
    send_it.call
    assert_text "Tick each refund that was made for the bank's enquiry."
    find("label", text: /\AS\$10,/).click
    send_it.call
    assert_text "S$50 is recorded as refunded for the bank's enquiry."
    assert_equal 5000, dispute.reload.refunded_cents
  ensure
    Payments.gateway = nil
  end
end
