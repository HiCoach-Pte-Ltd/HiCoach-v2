require "test_helper"
require_relative "admin_test_helper"

# Airwallex took money for a place in a class where it was only to hold it, so it paid for nothing (LeftOverPayment), and
# the student disputes it with their bank: staff hear of it as of any dispute, and no wallet moves.
class AdminLeftOverDisputesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include AdminTestHelper

  setup do
    travel_to t("2026-12-12 08:45")
    give_card(sarah)
    @bank = Payments.gateway = Payments::Fake.new
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def left = LeftOverPayment.sole

  # Sarah's place in Daniel's class on Wed 16 Dec, which costs S$80 alone and S$50 each for two. The bank took the S$80 at the approval.
  # It went to staff, as it did before such money paid for the place (Payments::TakenEarly.keeps?).
  def taken_place
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::TakenEarly.stub(:keeps?, false) { Payments::Sync.new(place.card_payments.sole, now: Time.current).call }
    assert_equal 8000, left.amount_cents
    place
  end

  # Airwallex's message about the dispute, as its webhook hands it on.
  def disputed(payment, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", cents: 8000)
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: cents, respond_by: t("2026-12-20 10:00"))
    before = [ Coach::Wallet.available_cents(daniel, Time.current), CoachEarning.count, Notification.count, UnpaidCharge.pluck(:amount_cents, :paid_at) ]
    Payments::Chargeback.new("dst_1", now: Time.current).call
    assert_equal before, [ Coach::Wallet.available_cents(daniel, Time.current), CoachEarning.count, Notification.count, UnpaidCharge.pluck(:amount_cents, :paid_at) ]
  end

  def disputes_page
    sign_in_staff unless @signed_in
    @signed_in = true
    get admin_disputes_path
    assert_response :ok
    response.parsed_body.at_css("main").text.squish
  end

  STORIES = {
    "the place is kept" => ->(_) { },
    "the place is given up" => ->(place) { GroupClasses::Leave.new(place.group_class, place.payer, learner_id: place.learner_id, scope: "this_class", now: Time.current).call },
    "two came, so S$50 is owed" => ->(place) {
      place.group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
      travel_to place.group_class.ends_at + 1.minute
      ClassPaymentsJob.perform_now
      assert_equal 5000, UnpaidCharge.find_by!(group_class_place: place).amount_cents
    },
    "the coach cancelled the class" => ->(place) { GroupClasses::Cancel.new(daniel, place.group_class, scope: "this_class", reason: "other", now: Time.current).call }
  }.freeze

  STORIES.each do |name, story|
    test "#{name}: the dispute is on staff's list with its last day, and nobody's money moves" do
      place = taken_place
      instance_exec(place, &story)
      disputed(place.card_payments.find_by!(amount_cents: 8000))

      page = disputes_page
      assert_includes response.body, "Disputes (1)"
      [ "Wed 16 Dec 2026, 8:00 am (class)", "Sun 20 Dec 2026, 10:00 am", "Sarah Koh", "Daniel Reyes", "Needs HiCoach's answer", "dst_1",
        "S$80 (this money paid for nothing, so nothing comes off the coach's wallet; wait until the dispute is over, then settle it on the Unpaid page if it is still there)" ].each { assert_includes page, _1 }
      assert_nil left.settled_at
    end
  end

  # The words beside the disputed amount.
  def note = CardDispute.sole.then { Payments::Chargeback.note(CardDispute.find(_1.id)) }

  test "once it is over the page says what is left to settle, and once settled to check that nobody got it twice" do
    payment = taken_place.card_payments.sole
    { [ "WON", 8000 ] => "settle it on the Unpaid page if it is still there", [ "LOST", 8000 ] => "the bank gave all of it back, so mark it settled on the Unpaid page",
      [ "LOST", 3000 ] => "the bank gave S$30 of it back, so settle the other S$50 on the Unpaid page" }.each do |(status, cents), says|
      disputed(payment, status: status, cents: cents)
      assert_equal "this money paid for nothing, so nothing comes off the coach's wallet; #{says}", note
    end
    left.update!(settled_at: Time.current)
    assert_match(/; it was already marked settled on the Unpaid page: check that nobody got it twice\z/, note)
  end

  test "an enquiry of the bank is listed as well, and the Unpaid page says to look there first" do
    payment = taken_place.card_payments.sole
    disputed(payment, stage: "RFI")
    assert_includes disputes_page, "The bank is asking for information"
    get admin_unpaid_lessons_path
    assert_includes response.parsed_body.at_css("main").text.squish, "Disputed with their bank: look there before you give anything back"
    assert_select "td a[href=?]", admin_disputes_path, "Disputed with their bank"
  end

  # With #1320: the coach earned nothing of it, so there is no refund to record and no last payout that waits for one.
  test "an enquiry HiCoach accepted has no refund to record, and a removed coach's last payout doesn't wait for one" do
    disputed(taken_place.card_payments.sole, stage: "RFI", status: "ACCEPTED")
    assert_equal [ true, false, false ], CardDispute.sole.then { [ _1.accepted_enquiry?, _1.refund_to_record?, _1.refund_awaited? ] }
    assert_not_includes disputes_page, "Record the refund"
  end

  test "the evidence for the bank says what was taken, not that S$0 was charged or that it waits for an approval" do
    place = taken_place
    disputed(place.card_payments.sole)
    sign_in_staff
    get evidence_admin_dispute_path(CardDispute.sole)
    page = response.parsed_body.at_css("main").text.squish
    assert_match(/Taken from the card S\$80 · recorded Sat 12 Dec 2026/, page)
    assert_not_includes page, "Charged to the card"

    left.update!(taken_at: t("2026-12-10 09:00"))
    get evidence_admin_dispute_path(CardDispute.sole)
    assert_match(/Taken from the card S\$80 · Thu 10 Dec 2026, 9:00 am/, response.parsed_body.at_css("main").text.squish, "where HiCoach knows when the card paid")

    get admin_group_class_path(place.group_class)
    page = response.parsed_body.at_css("main").text.squish
    assert_includes page, "S$80: nothing was owed for it: the money was only to be held"
    assert_includes page, "Disputed with their bank"
    assert_not_includes page, "Waiting for the bank's approval"
  end

  test "a lesson paid another way while the bank's screen was open, then taken again: the same" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    owed.update!(paid_at: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(lesson.card_payments.sole, now: Time.current).call
    disputed(lesson.card_payments.sole)

    assert_includes disputes_page, "this money paid for nothing"
    get evidence_admin_dispute_path(CardDispute.sole)
    page = response.parsed_body.at_css("main").text.squish
    assert_match(/Taken from the card S\$80/, page)
    assert_not_includes page, "Waiting for the bank's approval"
  end

  test "money HiCoach never heard was taken: its dispute is listed all the same" do
    payment = taken_place.card_payments.sole
    left.destroy!
    disputed(payment.reload)
    assert_equal 8000, CardDispute.sole.amount_cents
    assert_includes disputes_page, "HiCoach has no record that this money was taken, so nothing comes off the coach's wallet: look at the payment in Airwallex's web app"
  end

  test "it doesn't lower what the student spent, and a removed coach's payout doesn't wait for it" do
    payment = taken_place.card_payments.sole
    spent = -> { Admin::Students::Page.new(User.find(sarah.id), now: Time.current).spent_cents }
    before = spent.call
    disputed(payment)
    assert_equal before, spent.call
    daniel.update_columns(removed_at: 15.days.ago)
    assert_nil Coach::RemovedPayout.new(daniel, now: Time.current).waits_for
  end

  test "money the bank is still deciding about doesn't pay what is owed later, nor once the bank gave it back; won, it does" do
    place = taken_place
    instance_exec(place, &STORIES.fetch("two came, so S$50 is owed"))
    payment = place.card_payments.sole
    owed = UnpaidCharge.find_by!(group_class_place: place)
    earned = CoachEarning.count

    [ %w[RFI REQUIRES_RESPONSE], %w[CHARGEBACK CHALLENGED], %w[CHARGEBACK LOST], %w[RFI ACCEPTED] ].each do |stage, status|
      disputed(payment, stage: stage, status: status)
      travel 5.minutes
      ClassPaymentsJob.perform_now
      assert_equal [ "needs_action", false, earned ], [ payment.reload.status, owed.reload.paid?, CoachEarning.count ], "#{stage} #{status}"
    end

    disputed(payment, status: "WON")
    travel 5.minutes
    ClassPaymentsJob.perform_now
    assert_equal [ "charged", true, earned + 1 ], [ payment.reload.status, owed.reload.paid?, CoachEarning.count ]
    # The class cost S$50, so that is what the coach earns from, and the other S$30 goes back to the card.
    assert_equal [ 8000, [ place.fee.coach_receives_cents(5000) ] ], [ payment.charged_cents, CoachEarning.where(group_class_place: place).pluck(:amount_cents) ]
    assert_equal [ [ 3000 ], 0 ], [ payment.card_refunds.pluck(:amount_cents), LeftOverPayment.count ]
  end

  test "a dispute heard of before the payment itself: what is owed for the lesson stays owed, and staff have the money on their list" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    payment = Payments::Approval.new(lesson, sarah, now: Time.current).start.then { lesson.card_payments.sole }
    @bank.intent_becomes(payment.intent_id, "SUCCEEDED")
    disputed(payment)
    assert_no_difference("CoachEarning.count") { Payments::Sync.new(payment, now: Time.current).call }
    assert_equal [ false, LeftOverPayment::DISPUTED ], [ owed.reload.paid?, left.why ]

    disputed(payment, status: "WON")
    Payments::Sync.new(payment, now: Time.current).call
    assert_equal [ true, "charged", 0 ], [ owed.reload.paid?, payment.reload.status, LeftOverPayment.count ]
  end

  test "staff can't mark a lesson's S$80 settled while the bank only asks about it, answered or not: won, it pays the lesson, and a later dispute is the coach's" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    payment = Payments::Approval.new(lesson, sarah, now: Time.current).start.then { lesson.card_payments.sole }
    @bank.intent_becomes(payment.intent_id, "SUCCEEDED")
    sign_in_approver
    says = "The bank is still deciding about this S$80. Settle it once the dispute is over."
    dated = "The bank is still deciding about this S$80. Settle it once the dispute is over, or from 11 Apr 2027 if Airwallex hasn't said by then how it ended."
    { "REQUIRES_RESPONSE" => says, "CHALLENGED" => dated, "EXPIRED" => dated }.each do |status, says|
      disputed(payment, stage: "RFI", status: status)
      Payments::Sync.new(payment, now: Time.current).call
      get admin_unpaid_lessons_path
      assert_select "td.admin-actions", text: says
      assert_select "form[action=?]", settle_admin_left_over_payment_path(left), 0
      post settle_admin_left_over_payment_path(left)
      assert_equal [ says, false ], [ flash[:alert], left.settled? ], status
    end

    disputed(payment, stage: "RFI", status: "WON")
    get admin_unpaid_lessons_path
    assert_select "form[action=?]", settle_admin_left_over_payment_path(left)
    Payments::Sync.new(payment, now: Time.current).call
    assert_empty LeftOverPayment.all
    @bank.dispute_becomes("dst_2", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    Payments::Chargeback.new("dst_2", now: Time.current).call
    assert_equal({ "lesson_charge" => 7612, "chargeback" => -8000 }, CoachEarning.where(lesson: lesson).pluck(:source, :amount_cents).to_h)
  end

  test "an enquiry that never ends stops Settled for 120 days, and a dispute that will end stops it for as long as it lasts" do
    payment = taken_place.card_payments.sole
    settle = lambda do |at|
      travel_to t(at)
      sign_in_approver
      get admin_unpaid_lessons_path
      button = css_select("form[action='#{settle_admin_left_over_payment_path(left)}']").any?
      post settle_admin_left_over_payment_path(left)
      [ button, left.settled? ]
    end
    disputed(payment, stage: "RFI", status: "CHALLENGED")
    assert_equal [ false, false ], settle.("2027-04-10 23:59")
    disputed(payment)
    assert_equal [ false, false ], settle.("2027-04-11 00:00")
    assert_equal "The bank is still deciding about this S$80. Settle it once the dispute is over.", flash[:alert]
    disputed(payment, stage: "RFI", status: "CHALLENGED")
    assert_equal [ true, true ], settle.("2027-04-11 00:00")
  end

  test "an answered enquiry doesn't stop Settled once another dispute of the money is lost" do
    payment = taken_place.card_payments.sole
    disputed(payment, stage: "RFI", status: "CHALLENGED")
    second = lambda do |status|
      @bank.dispute_becomes("dst_2", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_2", now: Time.current).call
      left.why_not_settle
    end
    assert_equal "The bank is still deciding about this S$80. Settle it once the dispute is over.", second.("CHALLENGED")
    assert_match(/, or from 11 Apr 2027 /, second.("WON"))
    assert_nil second.("LOST")
  end

  test "an enquiry that starts late stops Settled for 120 days of its own" do
    payment = taken_place.card_payments.sole
    travel_to t("2027-04-10 10:00")
    disputed(payment, stage: "RFI", status: "CHALLENGED")
    travel_to t("2027-08-07 23:59")
    assert_equal "The bank is still deciding about this S$80. Settle it once the dispute is over, or from 8 Aug 2027 if Airwallex hasn't said by then how it ended.", left.why_not_settle
    travel_to t("2027-08-08 00:00")
    assert_nil left.why_not_settle
  end

  # She has S$50 to pay for the class, and the bank is deciding about the S$80 taken for it.
  def disputed_and_owed
    place = taken_place
    instance_exec(place, &STORIES.fetch("two came, so S$50 is owed"))
    disputed(place.card_payments.sole)
    [ place, UnpaidCharge.find_by!(group_class_place: place) ]
  end

  def card_page = Student::CardPage.new(User.find(sarah.id), now: Time.current)
  def taken_for(place) = place.card_payments.reload.sort_by(&:amount_cents).map { [ _1.amount_cents, _1.status, _1.charged_cents ] }
  def earned_for(place) = CoachEarning.where(group_class_place: place).pluck(:amount_cents)

  test "she reads that the disputed money doesn't pay for it, and pays the S$50 once with Pay now; the S$80 goes back once, when HiCoach has won" do
    place, owed = disputed_and_owed
    assert_match(/\AS\$50 for your class on Wed 16 Dec, 8:00 am isn't paid: .*\. The S\$80 you disputed with your bank doesn't pay for it\.\z/, card_page.line(owed))
    assert_equal "Pay S$50 now", card_page.pay_button

    paid = Student::CardPage.pay(User.find(sarah.id), now: Time.current, shown_cents: 5000)
    assert_equal "S$50 paid. Thank you.", paid.notice
    assert owed.reload.paid?
    [ nil, "LOST", "WON", nil ].each_with_index do |status, i|
      disputed(place.card_payments.find_by!(amount_cents: 8000), status: status) if status
      travel 5.minutes
      ClassPaymentsJob.perform_now
      back = i > 1
      assert_equal [ [ 5000, "charged", 5000 ], back ? [ 8000, "returned", 8000 ] : [ 8000, "released", nil ] ], taken_for(place), status
      assert_equal [ [ 4720 ], [ 5000 ], 8000, false ], [ earned_for(place), @bank.captured.map(&:last), left.amount_cents, left.settled? ], status
      assert_equal back ? [ 8000 ] : [], CardRefund.pluck(:amount_cents), status
    end
  end

  test "HiCoach first hears of the S$80 with its dispute, and she pays the S$50 another way: once HiCoach wins, the S$80 goes back by itself, once" do
    place, owed = disputed_and_owed
    left.destroy!
    Student::CardPage.pay(User.find(sarah.id), now: Time.current, shown_cents: 5000)
    assert_equal [ true, LeftOverPayment::DISPUTED ], [ owed.reload.paid?, left.why ]
    assert_match(/settle it on the Unpaid page if it is still there\z/, note)
    assert_match(/if HiCoach wins, the money can still go back to the card by itself\z/, left.bank_note)
    [ nil, "LOST", "WON", nil ].each_with_index do |status, i|
      disputed(place.card_payments.find_by!(amount_cents: 8000), status: status) if status
      travel 5.minutes
      ClassPaymentsJob.perform_now
      assert_equal i > 1 ? [ 8000 ] : [], CardRefund.pluck(:amount_cents), status
      assert_equal [ 4720 ], earned_for(place)
    end
    assert_equal [ [ 5000, "charged", 5000 ], [ 8000, "returned", 8000 ] ], taken_for(place)
  end

  test "a lesson's disputed money that something else paid for stays with staff once HiCoach has won (M240)" do
    sign_in_approver
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    @bank.intent_becomes(Payments::Approval.new(Lesson.find(lesson.id), User.find(sarah.id), now: Time.current).start.fetch(:intent_id), "SUCCEEDED")
    disputed(lesson.card_payments.sole)
    Payments::Unpaid.mark_paid(owed, to: "hicoach", by: User.find_by!(email: "sam@hicoach.app"), now: Time.current)
    assert_equal LeftOverPayment::DISPUTED, left.why
    disputed(lesson.card_payments.sole, status: "WON")
    ClassPaymentsJob.perform_now
    assert_equal [ 0, true, "settle it on the Unpaid page" ], [ CardRefund.count, LeftOverPayment.open.exists?, note.split("; ").last ]
  end

  test "her place was cancelled late, and the money pays that once HiCoach has won: it doesn't go back as well" do
    place = taken_place
    disputed(place.card_payments.sole)
    place.update!(status: "cancelled", cancelled_at: Time.current)
    owed = UnpaidCharge.create!(group_class_place: place, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    @bank.dispute_becomes("dst_1", intent_id: place.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    2.times do
      travel 5.minutes
      ClassPaymentsJob.perform_now
    end
    assert_equal [ true, [ [ 8000, "charged", 8000 ] ], 0 ], [ owed.reload.paid?, taken_for(place), CardRefund.count ]
  end

  test "her place was cancelled late, she left her bank's screen for the S$50, and HiCoach has won: the S$80 pays it, so nobody tells her that it goes back" do
    place, owed = disputed_and_owed
    place.update!(status: "cancelled", cancelled_at: Time.current)
    Payments::ClassApproval.new(GroupClassPlace.find(place.id), User.find(sarah.id), now: Time.current).start
    disputed(place.card_payments.find_by!(amount_cents: 8000), status: "WON")
    assert_equal [ "released", false ], [ place.card_payments.find_by!(amount_cents: 8000).status, owed.reload.paid? ]
    assert_nil Payments::PlaceMoneyBack.line([ place.reload ], sarah)
  end

  test "her bank wants to approve the S$50: the approval opens, and pays it once" do
    place, owed = disputed_and_owed
    approval = -> { Payments::ClassApproval.new(GroupClassPlace.find(place.id), User.find(sarah.id), now: Time.current) }
    intent = approval.call.start.fetch(:intent_id)
    @bank.approve(intent)
    approval.call.finish(intent)
    assert owed.reload.paid?
    assert_equal [ [ [ 5000, "charged", 5000 ], [ 8000, "released", nil ] ], [ 4720 ] ], [ taken_for(place), earned_for(place) ]
  end

  test "the approval page asks for the S$50 only while the S$80 doesn't pay for the class" do
    place = taken_place
    page = -> { Payments::ClassApproval.new(GroupClassPlace.find(place.id), User.find(sarah.id), now: Time.current) }
    asks = -> { page.call.then { [ _1.reason, (_1.amount_cents if _1.reason) ] } }
    payment = place.card_payments.sole
    disputed(payment)
    assert_equal [ nil, nil ], asks.call, "nothing is owed before the class"
    disputed(payment, status: "WON")

    instance_exec(place, &STORIES.fetch("two came, so S$50 is owed"))
    sorted_out = "S$80 was taken from your card for this class. HiCoach is sorting it out, so there is nothing to approve here."
    assert_equal [ [ nil, nil ], sorted_out ], [ asks.call, page.call.nothing_line ]
    [ %w[RFI REQUIRES_RESPONSE], %w[CHARGEBACK CHALLENGED], %w[CHARGEBACK LOST] ].each do |stage, status|
      disputed(payment, stage: stage, status: status)
      assert_equal [ :unpaid, 5000 ], asks.call, "#{stage} #{status}"
      # The first screen, still open, says nothing of "nothing to approve here".
      assert_equal "payment_not_approved", assert_raises(Requests::Refused) { page.call.finish(payment.intent_id) }.code
    end
    disputed(payment, status: "WON")
    assert_equal [ [ nil, nil ], sorted_out ], [ asks.call, page.call.nothing_line ]

    left.update!(settled_at: Time.current)
    assert_equal [ :unpaid, 5000 ], asks.call, "staff have settled the S$80"
  end

  test "HiCoach wins while her bank's screen for the S$50 is open: Airwallex's message changes nothing, and her next press uses the S$80 and asks for nothing" do
    place, owed = disputed_and_owed
    Payments::ClassApproval.new(GroupClassPlace.find(place.id), User.find(sarah.id), now: Time.current).start
    first = place.card_payments.find_by!(amount_cents: 8000)
    disputed(first, status: "WON")
    2.times { Payments::Sync.new(CardPayment.find(first.id), now: Time.current).call }
    assert_equal [ [ [ 5000, "needs_action", nil ], [ 8000, "released", nil ] ], false, 8000 ], [ taken_for(place), owed.reload.paid?, left.amount_cents ]

    Student::CardPage.pay(User.find(sarah.id), now: Time.current, shown_cents: 5000)
    assert_equal [ [ [ 5000, "released", nil ], [ 8000, "charged", 8000 ] ], true, [ 3000 ], 0 ],
                 [ taken_for(place), owed.reload.paid?, first.card_refunds.pluck(:amount_cents), LeftOverPayment.count ]
    assert_equal [ [ 4720 ], [] ], [ earned_for(place), @bank.captured ]
  end

  test "S$80 disputed for a lesson that costs S$160 by now, HiCoach wins while her bank's screen for the S$160 is open: Airwallex's message changes nothing" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    start = -> { Payments::Approval.new(Lesson.find(lesson.id), User.find(sarah.id), now: Time.current).start }
    @bank.intent_becomes(start.call.fetch(:intent_id), "SUCCEEDED")
    first = lesson.card_payments.sole
    disputed(first)
    lesson.reload.update!(ends_at: t("2026-12-10 12:00"))
    owed.update!(amount_cents: 16_000)
    start.call
    disputed(first, status: "WON")
    2.times { Payments::Sync.new(CardPayment.find(first.id), now: Time.current).call }
    assert_equal [ [ [ 8000, "released", nil ], [ 16_000, "needs_action", nil ] ], false, 8000 ], [ taken_for(lesson), owed.reload.paid?, left.amount_cents ]
    assert_equal [ 0, [] ], [ CoachEarning.where(lesson: lesson).count, @bank.captured ]
  end

  test "Pay now while the bank is deciding never uses the S$80, though it is on staff's list" do
    place, owed = disputed_and_owed
    2.times { Payments::Unpaid.use_money_taken(UnpaidCharge.find(owed.id), now: Time.current) }
    Student::CardPage.pay(User.find(sarah.id), now: Time.current, shown_cents: 5000)
    Payments::Unpaid.use_money_taken(UnpaidCharge.find(owed.id), now: Time.current)
    assert_equal [ [ [ 5000, "charged", 5000 ], [ 8000, "released", nil ] ], 8000 ], [ taken_for(place), left.amount_cents ]
  end

  # Of the S$80 the bank took S$30, and staff gave her the other S$50. HiCoach wins: S$30 is hers, and no more is here to pay with.
  { "her bank's screen was open" => "needs_action", "she had pressed Pay now before" => "released" }.each do |how, was|
    test "money staff gave part of by hand doesn't pay for the class when the bank's part comes back (#{how})" do
      place = taken_place
      first = place.card_payments.sole
      disputed(first, status: "LOST", cents: 3000)
      left.update!(settled_at: Time.current)
      instance_exec(place, &STORIES.fetch("two came, so S$50 is owed"))
      first.reload.update!(status: was)
      disputed(first, status: "WON", cents: 3000)
      assert_equal [ 3000, false ], [ left.still_cents, left.settled? ]

      2.times { Payments::Sync.new(CardPayment.find(first.id), now: Time.current).call }
      assert_not UnpaidCharge.find_by!(group_class_place: place).paid?
      Student::CardPage.pay(User.find(sarah.id), now: Time.current, shown_cents: 5000)
      assert_equal [ [ [ 5000, "charged", 5000 ], [ 8000, "released", nil ] ], [ 4720 ] ], [ taken_for(place), earned_for(place) ]
      assert_equal [ 3000, false, [ 5000 ] ], [ left.still_cents, left.settled?, @bank.captured.map(&:last) ]
    end
  end

  test "staff mark the S$50 paid to HiCoach while the bank is deciding; the S$80 can't be marked settled until it has" do
    place, owed = disputed_and_owed
    sign_in_approver
    post settle_admin_left_over_payment_path(left)
    assert_equal "The bank is still deciding about this S$80. Settle it once the dispute is over.", flash[:alert]
    assert_not left.settled?

    Payments::Unpaid.mark_paid(owed, to: "hicoach", by: User.find_by!(email: "sam@hicoach.app"), now: Time.current)
    assert_equal [ true, [ 4720 ], [ [ 8000, "released", nil ] ], [] ], [ owed.reload.paid?, earned_for(place), taken_for(place), @bank.captured ]

    disputed(place.card_payments.sole, status: "LOST")
    post settle_admin_left_over_payment_path(left)
    assert left.settled?
  end

  test "money nobody heard was taken is put on staff's list before what is owed is paid another way" do
    place, owed = disputed_and_owed
    left.destroy!
    Payments::Unpaid.settle(UnpaidCharge.find(owed.id), now: Time.current)
    assert_equal [ true, 8000, LeftOverPayment::DISPUTED ], [ owed.reload.paid?, left.amount_cents, left.why ]
  end

  test "HiCoach wins and the job counts the S$80 just as she presses Pay now: it stays counted, and nothing more is taken" do
    place, owed = disputed_and_owed
    payment = place.card_payments.sole
    real = Payments::Sync.instance_method(:call)
    make = Payments::Sync.method(:new)
    job_comes_between = lambda do |sync|
      real.bind_call(sync)
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      real.bind_call(make.call(CardPayment.find(payment.id), now: Time.current))
    end
    pressed = ->(taken, now:) { make.call(taken, now: now).tap { |sync| sync.define_singleton_method(:call) { job_comes_between.call(self) } } }
    Payments::Sync.stub(:new, pressed) { Payments::Unpaid.settle(UnpaidCharge.find(owed.id), now: Time.current) }
    assert_equal [ [ [ 8000, "charged", 8000 ] ], true, [] ], [ taken_for(place), owed.reload.paid?, @bank.captured ]
  end

  test "no job sets a lesson's disputed money aside while the bank decides, so it pays the lesson when HiCoach wins" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    @bank.intent_becomes(Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id), "SUCCEEDED")
    payment = lesson.card_payments.sole
    disputed(payment)
    jobs = [ CardHoldsJob, CardChargesJob ]
    4.times do
      jobs.each(&:perform_now)
      assert_equal [ "needs_action", false ], [ payment.reload.status, owed.reload.paid? ]
      travel 40.minutes
    end

    disputed(payment, status: "WON")
    jobs.each(&:perform_now)
    assert_equal [ "charged", true, [ 7612 ], 0, [] ],
                 [ payment.reload.status, owed.reload.paid?, CoachEarning.where(lesson: lesson).pluck(:amount_cents), LeftOverPayment.count, @bank.captured ]
  end

  test "money taken while staff have stopped the cards is still seen, and no job tries to let it go" do
    lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
    @bank.intent_becomes(intent, "SUCCEEDED")
    payment = lesson.card_payments.sole
    disputed(payment)
    Payments::Sync.new(payment, now: Time.current).call
    assert_equal [ 8000, "the student disputes it with their bank" ], [ left.amount_cents, left.why ]
    travel 40.minutes
    @bank.stub(:release, ->(*) { flunk "asked to let go money that was taken" }) { [ CardHoldsJob, CardChargesJob ].each(&:perform_now) }
    assert_equal [ "needs_action", false ], [ payment.reload.status, owed.reload.paid? ]

    pause.update!(ended_at: Time.current)
    disputed(payment, status: "WON")
    [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
    assert_equal [ "charged", true, [] ], [ payment.reload.status, owed.reload.paid?, @bank.captured ]
  end

  { "nobody paid" => false, "HiCoach paid" => true }.each do |whom, covered|
    test "staff decide a disagreement for her while her bank decides, and #{whom} the coach: nothing is owed, and the S$80 is staff's, also when HiCoach wins" do
      lesson = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-11 10:00"), ends_at: t("2026-12-11 11:00"))
      owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "needs_approval")
      @bank.intent_becomes(Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id), "SUCCEEDED")
      payment = lesson.card_payments.sole
      disputed(payment)
      staff = sign_in_approver
      Payments::Unpaid.cover(owed, by: staff, now: Time.current) if covered
      assert_equal covered ? 7612 : 0, CoachEarning.where(lesson: lesson).sum(:amount_cents)
      disagreement = Disagreements::Write.new(lesson, user: sarah, side: "student", text: "It was half an hour.", now: Time.current).call

      get admin_disagreements_path
      assert_includes response.body, "Sarah no longer owes S$80"
      press = -> { post "/admin/disagreements/#{disagreement.id}/decide", params: { choice: "refunded-60", decision: "The photos show it." } }
      press.call
      assert_equal "Decided: it goes back to the student. Both sides are told.", flash[:notice]
      press.call
      assert_select ".admin-flash-error", text: /\AAlready decided by .+\. Gave back 1 h: no longer owed\.\z/

      disputed(payment, status: "WON")
      [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
      assert_equal [ "released", UnpaidCharge::NOBODY, 0, 8000, [], {} ],
                   [ payment.reload.status, owed.reload.paid_to, CoachEarning.where(lesson: lesson).sum(:amount_cents), left.amount_cents, @bank.captured, @bank.refunds ]
      get admin_unpaid_lessons_path
      assert_match(/S\$80/, response.parsed_body.at_css("main").text)
    end
  end
end
