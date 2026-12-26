require "test_helper"
require_relative "admin_test_helper"

# The dispute log in the admin panel (spec, "Weather reports, coach no-show and contests", Joshua,
# 11 Dec 2026): what Lisa and Daniel each wrote about Chloe's lesson, and HiCoach's decision.
class AdminDisagreementsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lesson = lessons(:chloe_today)

  def disagreement
    @disagreement ||= write(lesson, users(:lisa), "Daniel left at 11:30.")
  end

  # The student's words, half an hour after the lesson.
  def write(lesson, user, text, file_ids: [])
    travel_to t("2026-12-12 12:30") do
      Disagreements::Write.new(lesson, user: user, side: "student", text: text, file_ids: file_ids, now: Time.current).call
    end
  end

  def page
    get admin_disagreements_path
    assert_response :ok
    CGI.unescapeHTML(response.body)
  end

  # What the browser asks before the form is sent.
  def assert_asks(path, question)
    assert_equal question, css_select("form[action='#{path}']").sole["data-ask"]
  end

  test "the page says how many decided ones there are when it doesn't show them all, and opens them all" do
    sign_in_approver
    earlier = write(lessons(:marcus_today), users(:marcus), "Daniel left early.")
    [ [ disagreement, "2026-12-12 14:00" ], [ earlier, "2026-12-12 13:00" ] ].each do |it, at|
      it.update_columns(decided_at: t(at), decided_by_id: users(:priya).id, outcome: "unchanged", decision: "Both photos show 12:00.")
    end
    assert_not_includes page, "are shown."
    stub_const(Admin::DisagreementsController, :DECIDED_SHOWN, 1) do
      text = page
      assert_includes text, "The last 1 are shown."
      assert_not_includes text, "Daniel left early."
      get css_select("a").find { _1.text == "All 2 decided" }["href"]
      assert_includes response.body, "Daniel left early."
      assert_not_includes response.body, "are shown."
    end
  end

  # M255: S$160 was owed, HiCoach paid Daniel, and her card has paid S$80 since.
  test "staff read what else comes off the coach before they give the whole lesson back" do
    disagreement
    UnpaidCharge.create!(lesson: lesson, payer: users(:lisa), amount_cents: 16_000, reason: "issuer_declined", covered_at: t("2026-12-12 12:10"),
                         covered_by: users(:priya), paid_at: t("2026-12-12 12:20"))
    CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged", amount_cents: 8000, charged_cents: 8000,
                        intent_id: "int_1", settled_at: t("2026-12-12 12:20"))
    sign_in_approver
    lesson.update_columns(status: "completed")
    assert_includes page, "HiCoach paid Daniel S$153.24 for this lesson while Lisa still owed it, and Lisa's card has paid S$80 since. " \
                          "If all of the lesson goes back, the other S$73.24 comes off Daniel's wallet too."
  end

  test "the people in a decided disagreement link to their pages, a child to the parent who pays" do
    sign_in_staff
    marcus = users(:marcus)
    his = write(lessons(:marcus_today), marcus, "Daniel left early.")
    [ [ disagreement, "2026-12-12 14:00" ], [ his, "2026-12-12 13:00" ] ].each do |it, at|
      it.update_columns(decided_at: t(at), decided_by_id: users(:priya).id, outcome: "unchanged", decision: "Both photos show 12:00.")
    end
    page
    links = css_select("[aria-label=Decided] tbody tr").map { |row| row.css("a").drop(1).map { [ _1.text, _1["href"] ] } }
    daniel = [ "Daniel Reyes", admin_coach_path(coach_profiles(:daniel)) ]
    lisa = [ "Lisa Moh", admin_student_path(users(:lisa)) ]
    assert_equal [ [ lisa, daniel, lisa ], [ [ marcus.name, admin_student_path(marcus) ], daniel, [ marcus.name, admin_student_path(marcus) ] ] ], links
    assert_equal [ "ChloePaid by Lisa Moh", marcus.name ], css_select("[aria-label=Decided] tbody tr td:nth-child(2)").map { _1.text.squish }
  end

  test "signed out, the page asks to sign in" do
    get admin_disagreements_path
    assert_redirected_to admin_sign_in_path
  end

  test "the page shows what each side wrote, and the bar counts it" do
    sign_in_staff
    assert_includes page, "No open disagreements."
    disagreement
    CoachEarning.create!(coach_profile: coach_profiles(:daniel), lesson: lesson, amount_cents: 7612, source: "lesson_charge",
                         earned_at: t("2026-12-12 12:00"))
    text = page
    [ "Disagreements (1)", "Chloe with Daniel Reyes, Sat 12 Dec 2026, 11:00 am", "Lisa Moh", "Daniel left at 11:30.",
      "S$76.12 waits for Daniel Reyes", "The coach hasn't answered yet." ].each { assert_includes text, _1 }
    assert_not_includes text, "didn't show up,"
    StudentNoShows.record(lesson, now: t("2026-12-12 11:20"))
    assert_includes page, "Daniel Reyes recorded that Chloe didn't show up, Sat 12 Dec 2026, 11:20 am."
    assert_not_includes text, "Leave it as it is"
    assert_includes text, "Only staff named to approve payouts can decide."

    Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: "We finished at 12.", now: t("2026-12-12 13:00")).call
    assert_includes page, "We finished at 12."
  end

  test "a lesson moved from the old app says it was paid there, not that nothing was charged" do
    sign_in_staff
    disagreement
    lesson.update!(paid_in_old_app: true)
    text = page
    assert_includes text, "paid in the old app"
    assert_not_includes text, "nothing charged to a card"
  end

  test "a lesson cancelled in the old app says to look there for its payment, not that nothing was charged" do
    sign_in_staff
    disagreement
    V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: 1.hour.from_now)
    Cancellation.create!(lesson: lesson, reason: "coach", inside_window: false)
    lesson.update_columns(status: "cancelled")
    text = page
    assert_includes text, "look in the old app for its payment"
    assert_not_includes text, "nothing charged to a card"
  end

  test "a lesson whose card said no shows what is still owed, until it is paid" do
    sign_in_staff
    disagreement
    assert_not_includes page, "not paid yet"
    owed = UnpaidCharge.create!(lesson: lesson, payer: lesson.payer, amount_cents: 8000, reason: "declined")
    assert_match(/nothing charged to a card ·\s+S\$80 not paid yet ·/, page)
    owed.update!(paid_at: Time.current, paid_to: "hicoach")
    assert_not_includes page, "not paid yet"
  end

  test "money taken for a lesson the coach didn't come to, because the bank's answer was lost: staff don't read that nothing was charged" do
    sign_in_staff
    disagreement
    lesson.update_columns(status: "cancelled")
    Cancellation.create!(lesson: lesson, reason: "coach_no_show", inside_window: false, cancelled_at: t("2026-12-12 23:59"), cancelled_by: lesson.payer)
    payment = CardPayment.create!(lesson: lesson, payer: lesson.payer, payment_card: give_card(lesson.payer), status: "returned", amount_cents: 8000,
                                  charged_cents: 8000, intent_id: "int_lost")
    refund = payment.card_refunds.create!(amount_cents: 8000, status: "failed")
    LeftOverPayment.create!(card_payment: payment, amount_cents: 8000, why: LeftOverPayment::ASKED_FOR, card_refund: refund)
    said = "S$80 already taken from #{lesson.payer.name}'s card"
    text = page
    assert_includes text, "#{said} ·"
    assert_match(/card<\/strong>, taken for the lesson with/, text)
    [ "nothing charged to a card", "Nothing was charged" ].each { assert_not_includes text, _1 }
    refund.update!(settled_at: Time.current, settled_by: users(:nina))
    assert_includes page, "#{said}, and settled by hand ·"
    refund.update!(status: "done", settled_at: nil, settled_by: nil)
    assert_includes page, "#{said}, and given back ·"
  end

  test "money taken before a lesson the coach didn't come to is said to have come back as credit, not that nothing was charged" do
    sign_in_staff
    disagreement
    lesson.update_columns(status: "cancelled")
    Cancellation.create!(lesson: lesson, reason: "coach_no_show", inside_window: false, cancelled_at: t("2026-12-12 23:59"), cancelled_by: lesson.payer)
    CardPayment.create!(lesson: lesson, payer: lesson.payer, payment_card: give_card(lesson.payer), status: "held", amount_cents: 8000, charged_cents: 8000,
                        taken_early_at: t("2026-12-10 09:00"), intent_id: "int_early")
    Payments::TakenEarly.to_credit(CardPayment.find_by!(intent_id: "int_early"), now: t("2026-12-12 23:59"))
    text = page
    payer = lesson.payer.name
    assert_includes text, "the S$80 already taken from #{payer}'s card came back as 1 h of credit"
    [ "nothing charged to a card", "Nothing was charged" ].each { assert_not_includes text, _1 }
  end

  test "a lesson cancelled because the coach didn't show up doesn't say its credit was used: it went back" do
    sign_in_staff
    lesson.update_columns(reserved_credit_minutes: 60)
    disagreement
    assert_includes page, "1 h of credit used"
    lesson.update_columns(status: "cancelled")
    Cancellation.create!(lesson: lesson, reason: "coach_no_show", inside_window: true, cancelled_at: t("2026-12-12 11:30"), cancelled_by: users(:lisa))
    assert_not_includes page, "of credit used"
  end

  test "someone who approves payouts decides, and it moves to the decided ones" do
    sign_in_approver
    disagreement
    assert_includes page, "Leave it as it is"
    post decide_admin_disagreement_path(disagreement), params: { decision: "Because." }
    assert_response :unprocessable_entity
    assert_select "#disagreement-#{disagreement.id} textarea", text: "Because."
    assert_includes CGI.unescapeHTML(response.body), "Pick a decision."
    post decide_admin_disagreement_path(disagreement), params: { choice: "unchanged", decision: " " }
    assert_select "#disagreement-#{disagreement.id} option[selected][value=unchanged]"
    assert_includes CGI.unescapeHTML(response.body), "Type why, in up to 1,000 characters."

    post decide_admin_disagreement_path(disagreement), params: { choice: "unchanged", decision: "The chat shows the lesson ran to 12." }
    follow_redirect!
    text = CGI.unescapeHTML(response.body)
    [ "Decided: the lesson stays as it is. Both sides are told.", "No open disagreements.", "The chat shows the lesson ran to 12." ]
      .each { assert_includes text, _1 }
    assert_equal "unchanged", disagreement.reload.outcome

    # Pressed again because the answer was lost, with another choice by now.
    post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-30", decision: "The chat shows the lesson ran to 12." }
    assert_response :unprocessable_entity
    assert_select ".admin-flash-error", text: /\AAlready decided by Sam Staff on .+\. Stays as it is\.\z/
    assert_equal "unchanged", disagreement.reload.outcome
  end

  # Staff opened the page with Lisa's words only. Daniel sends his, then Lisa a photo, while they type.
  test "nothing is decided on a page opened before the other side answered or a file came: staff read it first, and what they typed is kept" do
    sign_in_approver
    form = -> { css_select("#disagreement-#{disagreement.id} input[name=sent]").sole["value"] }
    disagreement
    page
    { "Daniel answers" => -> { Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: "We played to 12.", now: Time.current).call },
      "Lisa adds a photo" => lambda do
        DisagreementFile.create!(lesson: lesson, disagreement: disagreement, side: "student", uploaded_by: users(:lisa),
                                 key: "disagreements/x.jpg", name: "court.jpg", content_type: "image/jpeg", attached_at: Time.current)
      end }.each do |what, sends|
      seen = form.call
      sends.call
      post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-30", decision: "Both photos show 11:30.", sent: seen }
      assert_response :unprocessable_entity, what
      assert_select ".admin-flash-error", text: "Nothing is decided yet. More was sent about this lesson after you opened this page. Read it, then decide."
      assert_select "#disagreement-#{disagreement.id} textarea", text: "Both photos show 11:30."
      assert_nil disagreement.reload.decided_at
    end
    assert_includes CGI.unescapeHTML(response.body), "We played to 12."
    post decide_admin_disagreement_path(disagreement), params: { choice: "unchanged", decision: "The photo shows 12:00.", sent: form.call }
    assert_redirected_to admin_disagreements_path
    assert_equal "unchanged", disagreement.reload.outcome
  end

  test "someone who approves payouts pays the coach what went back by mistake, once, and the page keeps why" do
    sign_in_approver
    disagreement.update!(outcome: "refunded", decision: "All of it.", refunded_minutes: 60, refunded_cents: 8000, decided_at: t("2026-12-12 14:00"),
                         decided_by: users(:priya))
    CoachEarning.create!(coach_profile: coach_profiles(:daniel), lesson: lesson, amount_cents: -8000, source: "refund", earned_at: t("2026-12-12 14:00"))
    assert_includes page, "S$80 came off the coach's wallet."
    path = make_up_admin_disagreement_path(disagreement)
    assert_asks path, "Pay S${amount} of HiCoach's money into Daniel Reyes's wallet? They are told. This is final. The student keeps what went back."

    post path, params: { amount: "90", reason: "Half was meant." }
    assert_response :unprocessable_entity
    assert_includes CGI.unescapeHTML(response.body), "S$80 came off Daniel's wallet for this lesson. Type that much or less."
    assert_select "details[open] input[name=amount][value='90']"
    assert_select "details[open] textarea[name=reason]", "Half was meant."

    post path, params: { amount: "40", reason: "Half was meant." }
    assert_redirected_to admin_disagreements_path(anchor: "decided")
    follow_redirect!
    text = CGI.unescapeHTML(response.body)
    [ "HiCoach paid S$40 into Daniel Reyes's wallet.", "HiCoach paid S$40 to the coach, because too much went back:", "Half was meant." ].each { assert_includes text, _1 }
    assert_select "form[action='#{path}']", count: 0
    get admin_lesson_path(lesson)
    assert_includes response.body, "Paid to the coach by HiCoach: too much went back"
  end

  test "the same for a place in a group class" do
    sign_in_approver
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-11 08:00"), ends_at: t("2026-12-11 09:00"),
                                     capacity: 4, min_students: 1, status: "open", location_name: "Kallang Tennis Centre")
    place = group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    decided = Disagreement.create!(group_class_place: place, side: "student", opened_by: users(:lisa), opened_at: t("2026-12-11 10:00"), reason: "Nobody came.",
                                   outcome: "refunded", decision: "All of it.", refunded_minutes: 60, refunded_cents: 5000, decided_at: t("2026-12-12 14:00"),
                                   decided_by: users(:priya))
    CoachEarning.create!(coach_profile: coach_profiles(:daniel), group_class_place: place, amount_cents: -5000, source: "refund", earned_at: t("2026-12-12 14:00"))
    assert_includes page, "S$50 came off the coach's wallet."
    post make_up_admin_disagreement_path(decided), params: { amount: "25", reason: "Half was meant." }
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "HiCoach paid S$25 into Daniel Reyes's wallet."
    assert_equal 2500, decided.reload.made_up_cents
    get admin_group_class_path(group_class)
    assert_includes response.body, "Paid to the coach by HiCoach: too much went back"
  end

  # Lisa closed her account after the lesson was cancelled because Daniel didn't show up; Daniel disagrees.
  test "before S$80 is charged after all, staff read that a closed account isn't charged, and the answer says the same" do
    lesson.update_columns(status: "cancelled", reserved_credit_minutes: 0)
    Cancellation.create!(lesson: lesson, reason: "coach_no_show", inside_window: true, cancelled_at: t("2026-12-12 11:30"), cancelled_by: users(:lisa))
    CreditBatch.where(payer: users(:lisa)).update_all(expires_on: Date.new(2026, 12, 11))
    travel_to t("2026-12-12 13:00")
    his = Disagreements::Write.new(lesson.reload, user: users(:daniel), side: "coach", text: "I was there.", now: Time.current).call
    path = decide_admin_disagreement_path(his)
    question = ->(told) { "Chloe with Daniel Reyes, Sat 12 Dec 2026, 11:00 am\n\n{choice}? This is final. #{told}" }
    with_payments do
      sign_in_approver
      page
      assert_equal question["Both sides are told."], css_select("form[action='#{path}']").sole["data-ask"]

      Identity::Access.shut!(users(:lisa), :closed_at, now: Time.current)
      told = "Daniel is told. Lisa can't read it: the account is closed."
      assert_includes page, "Lisa's account is closed, so S$80 can't be charged, now or later. If you charge it after all, Daniel is only paid if HiCoach pays"
      assert_equal question[told], css_select("form[action='#{path}']").sole["data-ask"]
      post path, params: { choice: "charged", decision: "The chat shows Daniel was there." }
      follow_redirect!
      text = CGI.unescapeHTML(response.body)
      assert_includes text, "Decided: the lesson went ahead after all. S$80 isn't charged, because Lisa's account is closed. " \
                            "HiCoach can pay Daniel: open Lisa's page, under Account. #{told}"
      assert_not_includes text, "within a few minutes"
      get admin_student_path(users(:lisa))
      assert_select "#not-charged tbody tr", 1
      assert_select "#not-charged", text: /S\$80/
    end
  end

  test "money goes back to Lisa's card, and a refund that fails can be sent again" do
    give_card(users(:lisa))
    lesson.update!(reserved_credit_minutes: 0)
    with_payments do |fake|
      travel_to(t("2026-12-12 08:45")) { Payments::PlaceHold.new(lesson, now: Time.current).call }
      travel_to(t("2026-12-12 12:01")) { CardChargesJob.perform_now }
      disagreement
      travel_to t("2026-12-12 13:00")
      sign_in_approver
      assert_includes page, "Give back 30 min: S$40 to Lisa's card"
      # The question before a final decision names the choice picked.
      assert_select "form[action=?][data-ask*=?]", decide_admin_disagreement_path(disagreement), "{choice}? This is final."
      post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-30", decision: "Both photos show 11:30." }
      follow_redirect!
      text = CGI.unescapeHTML(response.body)
      [ "Decided: it goes back to the student. Both sides are told.", "Gave back 30 min: S$40 to the card (not with Airwallex yet)" ]
        .each { assert_includes text, _1 }

      fake.refuse_refund = true
      CardRefundsJob.perform_now
      text = page
      [ "Disagreements (1)", "Refunds that didn't go through", "S$40 to Lisa Moh's card", "Send it again" ].each { assert_includes text, _1 }
      again = refund_again_admin_disagreement_path(disagreement, refund_id: CardRefund.sole.id)
      assert_asks again, "Send S$40 back to Lisa Moh's card again? It can't be taken back."
      fake.refuse_refund = false
      # A page from before the button named its refund.
      post refund_again_admin_disagreement_path(disagreement)
      assert_equal "This page was out of date, so nothing is sent. Check the amount and press again.", flash[:alert]
      assert CardRefund.sole.failed?
      post again
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), "S$40 is being sent back to the card again."
      CardRefundsJob.perform_now
      assert_not_waiting again
      assert_not_waiting refund_by_hand_admin_disagreements_path(CardRefund.sole.id), note: "PayNow", hicoach_paid: "yes", paid: "40"
      CardRefundsJob.perform_now
      assert_equal 4000, fake.refunds.values.sole[:amount_cents]
      assert_not_includes page, "Refunds that didn't go through"
    end
  end

  test "two refunds of one lesson that didn't go through: each button sends its own, also when it is pressed twice" do
    disagreement
    card = give_card(users(:lisa))
    lesson.update!(status: "completed")
    disagreement.update!(outcome: "refunded", decision: "Both photos show 11:30.", decided_by: users(:priya), decided_at: Time.current, refunded_cents: 5000,
                         refunded_credit_minutes: 0, refunded_minutes: 30)
    first, second = [ 3000, 2000 ].map do |cents|
      payment = lesson.card_payments.create!(payer: users(:lisa), payment_card: card, intent_id: "int_#{cents}", amount_cents: cents, status: "charged", settled_at: Time.current)
      payment.card_refunds.create!(amount_cents: cents, status: "failed", failure_reason: "The card is closed.")
    end
    sign_in_approver
    page
    again = [ first, second ].map { refund_again_admin_disagreement_path(disagreement, refund_id: _1.id) }
    assert_asks again.last, "Send S$20 back to Lisa Moh's card again? It can't be taken back."
    2.times { post again.last }
    assert_equal [ true, false ], [ first, second ].map { _1.reload.failed? }
    page
    assert_asks again.first, "Send S$30 back to Lisa Moh's card again? It can't be taken back."
  end

  test "a refund that the bank's enquiry paid a part of: staff read and write only what was still the student's, and who paid what" do
    give_card(users(:lisa))
    lesson.update!(reserved_credit_minutes: 0)
    with_payments do |fake|
      travel_to(t("2026-12-12 08:45")) { Payments::PlaceHold.new(lesson, now: Time.current).call }
      travel_to(t("2026-12-12 12:01")) { CardChargesJob.perform_now }
      disagreement
      travel_to t("2026-12-12 13:00")
      sign_in_approver
      post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-60", decision: "Both photos show it." }
      intent = CardPayment.last.intent_id
      fake.dispute_becomes("dst_1", intent_id: intent, stage: "RFI", status: "ACCEPTED", amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      CardRefundsJob.perform_now
      travel 1.hour
      made = fake.refund_in_web_app(intent, 2000, state: "ACCEPTED")
      Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: StaffMember.find_by!(approves_payouts: true).user)
      by_hand = refund_by_hand_admin_disagreements_path(CardRefund.sole.id)
      text = page
      assert_includes text, "S$60 of it is still Lisa's."
      assert_includes text, "No, the refund for the bank's enquiry covers it"
      assert_includes text, "It counts only with Yes. Leave out the S$20 already refunded for the bank's enquiry."
      assert_equal "60.00", css_select("input[name=paid]").sole["value"]
      post by_hand, params: { note: "PayNow", hicoach_paid: "no" }
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), "covers only S$20 of this, so S$60 was still to pay. Nothing was marked."
      post by_hand, params: { note: "S$60 by PayNow", hicoach_paid: "yes", paid: "60" }
      assert_includes page, "HiCoach S$60, the refund for the bank's enquiry S$20"
    end
  end

  test "part of a refund that came back from the bank after staff had settled it: only that part is sent again, and both parts are named" do
    give_card(users(:lisa))
    lesson.update!(reserved_credit_minutes: 0)
    with_payments do |fake|
      travel_to(t("2026-12-12 08:45")) { Payments::PlaceHold.new(lesson, now: Time.current).call }
      travel_to(t("2026-12-12 12:01")) { CardChargesJob.perform_now }
      disagreement
      travel_to t("2026-12-12 13:00")
      sign_in_approver
      post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-60", decision: "Both photos show it." }
      bank = ->(status) do
        travel 1.hour
        fake.dispute_becomes("dst_1", intent_id: CardPayment.last.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 6000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
      end
      bank.("LOST")
      CardRefundsJob.perform_now
      assert_includes page, "S$20 of the S$80 is still Lisa's, so settle that by hand."
      travel 1.hour
      post refund_by_hand_admin_disagreements_path(CardRefund.sole.id), params: { note: "S$20 by PayNow", hicoach_paid: "yes", paid: "20" }
      bank.("WON")

      text = page
      [ "Disagreements (1)", "S$60 to Lisa Moh's card", "S$60 came back from the bank after staff had marked S$80 as settled (\"S$20 by PayNow\")",
        "S$20 to the card (didn't go through, settled by hand)", "S$60 to the card (didn't go through: S$60 came back" ].each { assert_includes text, _1 }
      done = Lesson.find(lesson.id)
      money = Coach::LessonCardMoney.new(done, Lessons::Payment.new(done, now: Time.current), now: Time.current).call
      assert_equal [ :not_back, 8000 ], [ money.note, money.note_cents ]
      post refund_again_admin_disagreement_path(disagreement, refund_id: CardRefund.waiting_for_staff.sole.id)
      follow_redirect!
      assert_includes CGI.unescapeHTML(response.body), "S$60 is being sent back to the card again."
      CardRefundsJob.perform_now
      assert_equal [ 6000 ], fake.refunds.values.map { _1[:amount_cents] }
      assert_not_includes page, "Refunds that didn't go through"
    end
  end

  # Pressed on a page opened before: the reason, not "This page isn't here", and nothing is sent.
  def assert_not_waiting(path, **params)
    post path, params: params
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "That refund isn't waiting to be sent again."
  end

  test "a refund for a class of a month paid monthly that failed is sent again from the same page" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 2, monthly_price_cents: 18_000, rates: (1..2).map { { students: _1, hourly_rate_cents: 6000 } } }
    group_class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
    month = ClassMonth.create!(group_class_series: group_class.group_class_series, learner: learners(:chloe), payer: users(:lisa),
                               month: Date.new(2026, 12, 1), value_cents: 10_800, amount_cents: 10_800, status: "paid", intent_id: "int_month")
    refund = month.card_refunds.create!(amount_cents: 3600, status: "failed", failure_reason: "Card closed")
    sign_in_approver
    text = page
    [ "S$36 to Lisa Moh's card", "cancelled in December, which was paid monthly", "Card closed" ].each { assert_includes text.squish, _1 }
    assert_asks month_refund_again_admin_disagreements_path(refund.id), "Send S$36 back to Lisa Moh's card again? It can't be taken back."
    post month_refund_again_admin_disagreements_path(refund.id)
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "S$36 is being sent back to the card again."
    assert_equal "starting", refund.reload.status
    assert_not_waiting month_refund_again_admin_disagreements_path(refund.id)
  end

  # M141: S$81.07 taken early for a class that cost S$50.
  test "a refund that failed of money taken early for a class says so, and is sent again from the same page" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               rates: (1..2).map { { students: _1, hourly_rate_cents: 5000 } } }
    group_class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
    place = group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    paid = place.card_payments.create!(payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged", amount_cents: 5000, charged_cents: 8107,
                                       taken_early_at: t("2026-12-12 09:00"), settled_at: t("2026-12-16 09:00"), intent_id: "int_class")
    refund = paid.card_refunds.create!(amount_cents: 3107, status: "failed", failure_reason: "Card closed")
    sign_in_approver
    text = page
    [ "S$31.07 to Lisa Moh's card</strong>, for the class with Daniel Reyes on", "The coach was never paid for it.", "Card closed" ].each { assert_includes text.squish, _1 }
    assert_asks place_refund_again_admin_disagreements_path(refund.id), "Send S$31.07 back to Lisa Moh's card again? It can't be taken back."
    post place_refund_again_admin_disagreements_path(refund.id)
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "S$31.07 is being sent back to the card again."
    assert_equal "starting", refund.reload.status
    assert_not_waiting place_refund_again_admin_disagreements_path(refund.id)
  end

  test "a distance charge that couldn't go back to the card is listed, and an approver sends it again" do
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    payment = CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged", amount_cents: 9000,
                                  charged_cents: 9000, intent_id: "int_left", settled_at: Time.current)
    left = LeftOverPayment.record(payment, 1000, LeftOverPayment::DISTANCE)
    left.card_refund.update!(status: "failed", failure_reason: "Card closed")
    sign_in_approver
    assert_includes Nokogiri::HTML(page).text.squish, "S$10 to Lisa Moh's card, taken before the lesson with Daniel Reyes on Thu 10 Dec 2026, 10:00 am " \
                                                      "(the distance charge: no trip was made, so nobody has earned it). The coach was never paid it."
    assert_asks refund_again_admin_left_over_payment_path(left), "Send S$10 back to Lisa Moh's card again? It can't be taken back."
    post refund_again_admin_left_over_payment_path(left)
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "S$10 is being sent back to the card again."
    assert_equal "starting", left.card_refund.reload.status
    # Pressed again on an older page: they stay on the list it was pressed on, and read why not.
    post refund_again_admin_left_over_payment_path(left)
    assert_redirected_to admin_disagreements_path
    assert_equal "That refund isn't waiting to be sent again.", flash[:alert]
    # Staff can't also mark it as settled by hand.
    post settle_admin_left_over_payment_path(left)
    assert_equal "Lisa Moh's S$10 goes back to the card by itself, so there is nothing to settle.", flash[:alert]
    assert_not left.reload.settled?
  end

  test "a refund that failed for a package payment that never became a purchase says so, and is sent again" do
    daniel = coach_profiles(:daniel)
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    failed = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: users(:lisa), hours: 10,
                                     price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson", status: "failed", intent_id: "int_failed")
    refund = failed.card_refunds.create!(amount_cents: 95_500, status: "failed", failure_reason: "Card closed")
    sign_in_approver
    text = Nokogiri::HTML(page).text.squish
    assert_includes text, "S$955 to Lisa Moh's card, for a payment for a package with Daniel Reyes that didn't become a purchase. " \
                          "No credit was given for it."
    assert_not_includes text, "who was removed"
    failed.update!(paynow: true)
    assert_includes Nokogiri::HTML(page).text.squish, "S$955 to Lisa Moh's bank account, for a payment for a package with Daniel Reyes"
    assert_asks refund_again_admin_coach_removal_path(daniel, refund.id), "Send S$955 back to Lisa Moh's bank account again? It can't be taken back."
    post refund_again_admin_coach_removal_path(daniel, refund.id)
    assert_equal "starting", refund.reload.status
    assert_not_waiting refund_again_admin_coach_removal_path(daniel, refund.id)
  end

  # Every staff member reads this page, so a refund it can't show would close it to all of them.
  test "a failed refund of every kind is on the page, and one that has no disagreement is there without its button" do
    coach, lisa = coach_profiles(:daniel), users(:lisa)
    give_card(lisa)
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    create_class = lambda do |date, repeats: false|
      params = { starts_at: "#{date}T08:00:00+08:00", duration_minutes: 60, repeats: repeats, location_name: "Kallang Tennis Centre", capacity: 4,
                 min_students: 1, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
      GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
    end
    place = ->(date) { create_class.(date).places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed") }
    charged = lambda do |subject|
      subject.card_payments.create!(payer: lisa, payment_card: lisa.payment_cards.first, amount_cents: 9000, charged_cents: 9000, status: "charged",
                                    intent_id: "int_#{subject.id}")
    end
    weekly = create_class.("2026-12-17", repeats: true).group_class_series
    month = lambda do |status, first|
      ClassMonth.create!(group_class_series: weekly, learner: learners(:chloe), payer: lisa, month: first, value_cents: 9000, amount_cents: 9000,
                         status: status, intent_id: "int_#{status}")
    end
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    bought = lambda do |**more|
      PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: lisa, hours: 10, price_cents: 95_500,
                              charged_cents: 95_500, expiry_weeks: 52, payout: "per_lesson", status: "paid", **more)
    end
    disagreement
    disagreed = place.("2026-12-15")
    NoShowReport.create!(group_class_place: disagreed, status: "declined", reported_by: lisa, reported_at: t("2026-12-15 08:12"),
                         answered_by: coach.user, answered_at: t("2026-12-15 08:20"))
    Disagreement.create!(group_class_place: disagreed, side: "student", opened_by: lisa, opened_at: t("2026-12-15 09:30"), reason: "Nobody came.",
                         outcome: "refunded", refunded_minutes: 60, decision: "The camera shows it.", decided_at: t("2026-12-15 18:00"), decided_by: users(:nina))

    with_button = { "the lesson with Daniel Reyes" => charged.(lesson), "8:00 am. It is already off the coach's wallet." => charged.(disagreed),
                    "It is what the class didn't cost" => charged.(place.("2026-12-16")),
                    "missed or cancelled in December" => month.("paid", Date.new(2026, 12, 1)), "that was given up" => month.("failed", Date.new(2027, 1, 1)),
                    "card, for unused package credit" => bought.call, "bank account, for unused package credit" => bought.(paynow: true),
                    "card, for a payment for a package" => bought.(status: "failed"),
                    "bank account, for a payment for a package" => bought.(status: "failed", paynow: true),
                    # Credit of a payment taken early (Payments::TakenEarly): no package and no hours.
                    "for unused package credit with Daniel Reyes" => bought.(card_payment: charged.(lessons(:chloe_jan_2)), package: nil, hours: nil) }
    without = { "the lesson with Daniel Reyes" => charged.(lessons(:chloe_dec_19)) }
    kinds = with_button.to_a + without.to_a
    kinds.each_with_index { |(_, paid), i| travel_to(t("2026-12-20 10:00") + i.minutes) { paid.card_refunds.create!(amount_cents: 100 * (i + 1), status: "failed", failure_reason: "Card closed") } }

    sign_in_approver
    page
    cards = css_select("section.admin-card").select { _1.text.include?("Card closed") }
    assert_equal kinds.size, cards.size
    kinds.zip(cards).each_with_index do |((words, _), card), i|
      text = card.text.squish
      assert text.start_with?("S$#{i + 1} to Lisa Moh's "), text
      assert_includes text, words
      assert_includes text, "Settled another way?"
      assert_equal i < with_button.size, text.include?("Send it again"), text
      assert_equal i >= with_button.size, text.include?("It has no disagreement, so it can't be sent again from here."), text
    end

    # Airwallex may have made the newest one, so nobody is told to pay Lisa yet.
    travel_to CardRefund.maximum(:updated_at) + 29.minutes
    page
    newest = css_select("section.admin-card").find { _1.text.squish.start_with?("S$#{kinds.size} to Lisa Moh's ") }.text.squish
    assert_includes newest, "Don't pay Lisa another way before #{Copy.time(CardRefund.maximum(:updated_at) + 30.minutes)}: until then this refund may still have gone through."
    assert_not_includes newest, "Settled another way?"
  end

  test "a place in a class and a cancelled lesson are open together while payments are on, each with its own choices" do
    coach, lisa = coach_profiles(:daniel), users(:lisa)
    give_card(lisa)
    params = { starts_at: "2026-12-15T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
               rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    place = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
                                .places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    place.card_payments.create!(payer: lisa, payment_card: lisa.payment_cards.first, amount_cents: 6000, charged_cents: 6000, status: "charged", intent_id: "int_place")
    NoShowReport.create!(group_class_place: place, status: "declined", reported_by: lisa, reported_at: t("2026-12-15 08:12"), answered_by: coach.user, answered_at: t("2026-12-15 08:20"))
    Disagreement.create!(group_class_place: place, side: "student", opened_by: lisa, opened_at: t("2026-12-15 09:30"), reason: "Nobody came.")
    Disagreement.create!(lesson: lessons(:james_wong_cancelled), side: "student", opened_by: users(:lisa), opened_at: t("2026-12-15 09:40"), reason: "It was dry.")

    sign_in_approver
    with_payments do
      # Each one's own page leads to where it is decided.
      travel_to(t("2026-12-15 10:00")) do
        [ [ admin_group_class_path(place.group_class), place.disagreement, "Chloe's place" ],
          [ admin_lesson_path(lessons(:james_wong_cancelled)), lessons(:james_wong_cancelled).disagreement, "James Wong's lesson" ] ].each do |path, disagreement, whose|
          get path
          assert_select "p", text: "HiCoach hasn't decided about #{whose} yet. Open the disagreement"
          assert_select "a[href=?]", admin_disagreements_path(anchor: "disagreement-#{disagreement.id}")
          get admin_disagreements_path
          assert_select "#disagreement-#{disagreement.id}"
        end
        page
      end
      choices = css_select("section.admin-card[id^=disagreement-]").to_h { |card| [ card.css("h2").text.squish[/a place in a group class/] || "lesson", card.css("option, label").map { _1.text.squish } ] }
      assert_includes choices["a place in a group class"], "Give back 1 h (all of it): S$60 to Lisa's card"
      assert_includes choices["lesson"], "Leave it as it is"
    end
  end

  test "Daniel disagrees that he missed a class another student had reported the rain for: staff read who reported it and when" do
    coach, lisa, marcus = coach_profiles(:daniel), users(:lisa), users(:marcus)
    params = { starts_at: "2026-12-15T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
               rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
    chloe = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    his = group_class.places.create!(learner: learners(:marcus), payer: marcus, status: "confirmed")
    NoShowReport.create!(group_class_place: chloe, status: "accepted", reported_by: lisa, reported_at: t("2026-12-15 08:12"), answered_by: coach.user, answered_at: t("2026-12-15 08:20"))
    StudentWeatherReport.create!(group_class_place: his, status: "closed", reported_by: marcus, reported_at: t("2026-12-15 08:15"), stopped_at: t("2026-12-15 08:10"), answered_at: t("2026-12-15 08:20"))
    Disagreement.create!(group_class_place: chloe, side: "coach", opened_by: coach.user, opened_at: t("2026-12-15 09:30"), reason: "I was there.")
    disagreement

    sign_in_staff
    travel_to(t("2026-12-15 10:00")) { page }
    said = css_select("section.admin-card[id^=disagreement-] p").map { _1.text.squish }.grep(/weather/)
    assert_equal [ "Marcus Tan reported the weather, Tue 15 Dec 2026, 8:15 am. Stopped at 8:10 am, the coach didn't show up, so it wasn't asked any more." ], said
  end

  test "a refund for the package credit a lesson used, with a coach who has left, says so and is sent again" do
    with_payments do |fake|
      daniel = coach_profiles(:daniel)
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 3, price_cents: 41_926, payout: "per_lesson")
      intent_id = fake.create_payment(customer_id: "cus_lisa", amount_cents: 41_926, order_id: "package")
      purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: package.sport, payer: users(:lisa), hours: 3, price_cents: 41_926,
                                         charged_cents: 41_926, payout: "per_lesson", expiry_weeks: 52, status: "paid", intent_id: intent_id, paid_at: 1.day.ago)
      disagreement.update!(outcome: "refunded", decision: "Sorry.", decided_by: users(:nina), decided_at: Time.current, refunded_minutes: 60, refunded_cents: 13_405)
      refund = purchase.card_refunds.create!(amount_cents: 13_405, disagreement: disagreement, status: "failed", failure_reason: "insufficient balance")

      sign_in_approver
      assert_includes Nokogiri::HTML(page).text.squish, "S$134.05 to Lisa Moh's card, for package credit used for the lesson with Daniel Reyes on"
      again = refund_again_admin_disagreement_path(disagreement, refund_id: refund.id)
      assert_asks again, "Send S$134.05 back to Lisa Moh's card again? It can't be taken back."
      assert_includes Nokogiri::HTML(page).text.squish, "Gave back 1 h: S$134.05 to the card (didn't go through: insufficient balance)"
      post again
      assert_equal "S$134.05 is being sent back to the card again.", flash[:notice]
      assert_equal "starting", refund.reload.status
      assert_not_waiting again
    end
  end

  test "a decision from a page that said money for a package's credit is refused when none would go back, and can then be made" do
    give_card(users(:lisa))
    lesson.update!(reserved_credit_minutes: 0)
    with_payments do
      travel_to(t("2026-12-12 08:45")) { Payments::PlaceHold.new(lesson, now: Time.current).call }
      travel_to(t("2026-12-12 12:01")) { CardChargesJob.perform_now }
      path = decide_admin_disagreement_path(disagreement)
      travel_to t("2026-12-12 13:00")
      sign_in_approver
      seen = -> { css_select("form[action='#{path}'] input[name=bought_cents]").sole["value"] }
      decide = ->(cents) { post path, params: { choice: "refunded-30", decision: "Sorry.", bought_cents: cents } }
      decide["13405"]
      assert_includes CGI.unescapeHTML(response.body), "What goes back for the package's credit has changed. Choose again."
      assert_equal [ "0", false ], [ seen[], disagreement.reload.decided? ]
      decide[seen[]]
      assert disagreement.reload.decided?
    end
  end

  test "staff open the photos and PDFs each side sent" do
    MediaStore.current = MediaStore::Fake.new
    files = Disagreements::Files.new(lesson, user: users(:lisa), side: "student", now: t("2026-12-12 12:30"))
    id, unsent = Array.new(2) { files.start!(name: "court-booking.pdf", content_type: "application/pdf", byte_size: 2_000)[:id] }
    MediaStore.current.put(DisagreementFile.find(id).key, byte_size: 2_000, content_type: "application/pdf")
    write(lesson, users(:lisa), "Daniel left at 11:30.", file_ids: [ id ])
    get file_admin_disagreements_path(id)
    assert_redirected_to admin_sign_in_path

    sign_in_staff
    assert_includes page, %(href="#{file_admin_disagreements_path(id)}">court-booking.pdf</a>)
    get file_admin_disagreements_path(id)
    assert_redirected_to "https://storage.example.test/#{DisagreementFile.find(id).key}?expires_in=300"
    get file_admin_disagreements_path(unsent)
    assert_response :not_found
  end

  test "money somebody gave back in Airwallex's web app: the page says so, keeps what was written and offers only the rest" do
    sign_in_approver
    lesson.update!(status: "completed", rate_cents: 8000, payer: users(:lisa), reserved_credit_minutes: 0)
    CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged", amount_cents: 8000,
                        charged_cents: 8000, intent_id: "int_1", settled_at: t("2026-12-12 12:05"))
    disagreement
    assert_includes page, "look in Airwallex's web app whether somebody already did it there"
    made = Payments::RefundMade.new(refund: Payments::Refund.of(id: "rfd_web", state: "ACCEPTED"), request_id: "web", amount_cents: 4000, made_at: t("2026-12-12 13:00"), intent_id: "int_web")
    with_payments do |fake|
      fake.stub(:refunds_of, [ made ]) do
        post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-30", decision: "The chat shows half.", by_hand_cents: "0" }
        assert_response :unprocessable_entity
        assert_select ".admin-flash-error", text: /Nothing is decided yet\. S\$40 of this payment already went back at Airwallex/
        card = "#disagreement-#{disagreement.id}"
        assert_select "#{card} textarea", text: "The chat shows half."
        assert_select "#{card} p", "S$40 of this payment already went back at Airwallex. It counts, so only the rest is sent."
        assert_select "#{card} option[value=refunded-25]", count: 0
        assert_select "#{card} option", "Give back 1 h (all of it): S$40 to Lisa's card"
        assert_select "#{card} option[value=refunded-30]", "Give back 30 min: nothing more to send, S$40 went back already"
        seen = css_select("#{card} input[name=by_hand_cents]").sole["value"]

        # Nothing typed: the page still offers only the rest.
        post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-60", decision: "", by_hand_cents: seen }
        assert_select "#{card} option[value=refunded-25]", count: 0
        post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-60", decision: "All of it.", by_hand_cents: seen }
        assert_select ".admin-flash-error", text: "Say who pays the S$40 that already went back at Airwallex."
        assert_select "#{card} legend", "Who pays the S$40 that already went back at Airwallex?"
        assert_select "#{card} input[name=by_hand_paid_by][checked]", count: 0
        post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-60", decision: "", by_hand_cents: seen, by_hand_paid_by: "coach" }
        assert_select "#{card} input[name=by_hand_paid_by][value=coach][checked]"
        post decide_admin_disagreement_path(disagreement), params: { choice: "refunded-60", decision: "All of it.", by_hand_cents: seen, by_hand_paid_by: "coach" }
        assert_redirected_to admin_disagreements_path
      end
    end
    assert_equal 4000, CardRefund.sole.amount_cents
  end

  test "two are open: the one that waits longest stands first, and what was refused for one isn't in the other" do
    sign_in_approver
    disagreement
    travel_to t("2026-12-12 12:10")
    earlier = Disagreements::Write.new(lessons(:marcus_today), user: users(:marcus), side: "student", text: "Daniel left early.", now: Time.current).call
    travel_to t("2026-12-12 13:00")
    sign_in_approver
    page
    forms = [ earlier, disagreement ].map { decide_admin_disagreement_path(_1) }
    assert_equal forms, css_select("form[action$='/decide']").map { _1["action"] }

    post forms.last, params: { choice: "unchanged", decision: " Both photos show 11:30. " * 200 }
    assert_response :unprocessable_entity
    assert_equal [ "", "Both photos show 11:30." ], css_select("form[action$='/decide'] textarea").map { _1.text.strip.first(23) }
    assert_equal [ [], [ "unchanged" ] ], forms.map { |form| css_select("form[action='#{form}'] option[selected]").map { _1["value"] } }
  end

  # Presses a button of the form about a refund settled by hand, as the browser does: the button's own address, and every box.
  def press_settled(button, **typed)
    form = css_select("form[action$='/by_hand']").sole
    boxes = form.css("input, textarea").to_h { [ _1["name"], _1["value"].to_s ] }
    post form.css("button").find { _1.text.start_with?(button) }["formaction"], params: boxes.merge(typed.stringify_keys)
    follow_redirect!
    css_select("[data-said]").sole.text
  end

  test "a refund settled by hand: each button says who paid, a wrong amount marks nothing, and news from the bank is read first" do
    lesson.update!(status: "completed")
    disagreement.update!(outcome: "refunded", decision: "Both photos show 11:30.", decided_by: users(:priya), decided_at: Time.current, refunded_cents: 4050, refunded_minutes: 30)
    payment = lesson.card_payments.create!(payer: users(:lisa), payment_card: give_card(users(:lisa)), intent_id: "int_1", amount_cents: 8000, charged_cents: 8000,
                                           status: "charged", settled_at: Time.current)
    refund = payment.card_refunds.create!(amount_cents: 4050, status: "failed", failure_reason: "The card is closed.", airwallex_id: "rfd_1")
    sign_in_approver
    with_payments do
      page
      assert_equal "The bank gave nothing of this payment back, so its money can't cover any of this. Nothing was marked.", press_settled("No", note: "Looked at Airwallex")
      assert_equal "Write how much HiCoach paid in S$, like 84.05. Nothing was marked.", press_settled("Yes", note: "PayNow", paid: "40,50")

      CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "LOST", amount_cents: 6000, opened_at: Time.current)
      assert_equal "What this page says about the S$40.50 has changed since you opened it, so nothing was marked. Read it again below.",
                   press_settled("Yes", note: "PayNow", paid: "40.50")
      assert_not refund.reload.settled_by_hand?
      assert_equal "S$40.50 is marked as settled by hand. It won't be sent from here.", press_settled("Yes", note: "PayNow", paid: "40.5")
      assert_equal 4050, refund.reload.hicoach_paid_cents
    end
  end

  test "when Airwallex can't be reached, the choice and what was written stay on that disagreement" do
    sign_in_approver
    disagreement
    down = ->(*, **) { raise Payments::Unavailable, "timeout" }
    Disagreements::Decide.stub(:new, down) do
      post decide_admin_disagreement_path(disagreement), params: { choice: "unchanged", decision: "The chat shows the lesson ran to 12." }
    end
    assert_response :unprocessable_entity
    assert_select ".admin-flash-error", text: /nothing is decided yet/
    assert_select "#disagreement-#{disagreement.id} option[selected][value=unchanged]"
    assert_select "#disagreement-#{disagreement.id} textarea", text: "The chat shows the lesson ran to 12."
    assert_nil disagreement.reload.decided_at
  end

  test "other staff can't decide" do
    sign_in_staff
    post decide_admin_disagreement_path(disagreement), params: { choice: "unchanged", decision: "No." }
    assert_response :unprocessable_entity
    assert_includes CGI.unescapeHTML(response.body), "Only staff named to approve payouts can decide"
    assert_not disagreement.reload.decided?
  end

  def decide_refused
    travel_to t("2026-12-12 12:30")
    sign_in_approver
    @it = Disagreements::Write.new(lesson, user: users(:lisa), side: "student", text: "Daniel left at 11:30.", now: Time.current).call
    @decide = decide_admin_disagreement_path(@it)
    post @decide, params: { choice: "unchanged", decision: " " }
    assert_response :unprocessable_entity
  end

  test "signed out on a page that refused a decision, the page opens again after signing in" do
    decide_refused
    delete "/admin/sign_in"
    post @decide, params: { choice: "unchanged", decision: "Both photos show 12:00." }, headers: { "Referer" => "http://www.example.com#{@decide}" }
    sign_in_approver
    get response.parsed_body["open"]
    follow_redirect!
    assert_select "[data-refused]", /nothing was sent/
    assert_select "form[action='#{@decide}']", 1
  end

  test "a press on something gone, from a page that refused a decision, leads back to the page" do
    decide_refused
    post "/admin/disagreements/months/#{SecureRandom.uuid}/refund_again", headers: { "Referer" => "http://www.example.com#{@decide}" }
    2.times { follow_redirect! }
    assert_select "[data-refused]", Admin::BaseController::GONE
    assert_select "form[action='#{@decide}']", 1
  end

  test "what was typed to make up for an old decision comes back when it is refused" do
    travel_to t("2026-12-12 15:00")
    sign_in_approver
    old, newer = lessons(:chloe_today), lessons(:marcus_today)
    [ [ old, users(:lisa), "12:00" ], [ newer, users(:marcus), "14:00" ] ].each do |lesson, who, at|
      Disagreement.create!(lesson: lesson, side: "student", opened_by: who, opened_at: t("2026-12-12 11:50"), reason: "Left early.", outcome: "refunded", decision: "All of it.",
                           refunded_minutes: 60, refunded_cents: 8000, decided_at: t("2026-12-12 #{at}"), decided_by: users(:priya))
      CoachEarning.create!(coach_profile: coach_profiles(:daniel), lesson: lesson, amount_cents: -8000, source: "refund", earned_at: t("2026-12-12 #{at}"))
    end
    stub_const(Admin::DisagreementsController, :DECIDED_SHOWN, 1) do
      get admin_disagreements_path(decided: "all")
      form = make_up_admin_disagreement_path(old.disagreement)
      hidden = css_select("form[action='#{form}'] input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }
      post form, params: { **hidden, amount: "90", reason: "Half was meant." }
      assert_response :unprocessable_entity
      assert_select "form[action='#{form}'] input[name=amount][value='90']", 1
      assert_select "form[action='#{form}'] textarea", "Half was meant."
    end
  end
end
