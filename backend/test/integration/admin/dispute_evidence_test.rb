require "test_helper"
require_relative "admin_test_helper"

# A disputed lesson's evidence in one page (spec, "Chargebacks", 7 Dec 2026: "Evidence is kept for every lesson:
# booking, acceptance, calendar events, chat and reports"; slice 4).
class AdminDisputeEvidenceTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def sarah = users(:sarah_koh)
  def daniel = users(:daniel)

  setup do
    travel_to(t("2026-12-12 08:45"))
    @staff = sign_in_staff
    @lesson = travel_to(t("2026-12-01 09:00")) do
      create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
    end
    payment = CardPayment.create!(lesson: @lesson, payer: sarah, payment_card: give_card(sarah), status: "charged",
                                  amount_cents: 8000, charged_cents: 8000, intent_id: "int_1")
    @dispute = CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                   amount_cents: 8000, reason: "PRODUCT_NOT_RECEIVED", respond_by: t("2026-12-20 10:00"),
                                   opened_at: t("2026-12-12 08:45"))
  end

  def evidence = get(evidence_admin_dispute_path(@dispute))

  test "the dispute, the lesson, its history, calendars, reports and chat, with the chat's opening logged" do
    chat = Conversation.create!(coach_profile: @lesson.coach_profile, person: sarah)
    Message.create!(conversation: chat, sent_by: "student", sender: sarah, body: "Long ago", created_at: t("2026-10-01 09:00"))
    Message.create!(conversation: chat, sent_by: "student", sender: sarah, body: "Can we do Tuesday at 10?", created_at: t("2026-11-28 09:00"))
    Message.create!(conversation: chat, sent_by: "coach", sender: daniel, body: "See you at Kallang", created_at: t("2026-12-07 18:00"))
    connection = CalendarConnection.create!(user: daniel, google_account: "daniel@gmail.example")
    CalendarEvent.create!(calendar_connection: connection, record_type: "Lesson", record_id: @lesson.id, google_event_id: "ev1",
                          written: {}, created_at: t("2026-12-01 09:05"), updated_at: t("2026-12-01 09:05"))
    Disagreement.create!(lesson: @lesson, side: "student", opened_by: sarah, opened_at: t("2026-12-08 12:00"), reason: "The coach never came")

    evidence
    assert_response :ok
    body = response.body
    [ "dst_1", "S$80", "product not received", "Sun 20 Dec 2026, 10:00 am", "Tue 8 Dec 2026, 10:00 am to 11:00 am",
      sarah.email, "Google Calendar", "Tue 1 Dec 2026, 9:05 am", "Disagreement opened by the student", "The coach never came",
      "Can we do Tuesday at 10?", "See you at Kallang", "Your opening of the chat is logged." ].each do |text|
      assert_includes body, ERB::Util.html_escape(text), text
    end
    assert_not_includes body, "Long ago", "the chat from 30 days before the booking only"
    assert_operator body.index("Can we do Tuesday"), :<, body.index("See you at Kallang"), "oldest first"
    assert_select "section h2", "History"
    assert_select "button[data-print]", "Print or save as PDF"
    assert_equal [ [ @staff.id, chat.id ] ], ChatOpening.pluck(:staff_id, :conversation_id)
  end

  test "the bank reads when the card was charged and that no place was set, and nothing of the coach's wallet" do
    @dispute.card_payment.update!(settled_at: t("2026-12-08 11:05"))
    @lesson.update_columns(location_name: nil, location_detail: nil)
    CoachEarning.create!(coach_profile: @lesson.coach_profile, lesson: @lesson, amount_cents: 7612, source: "lesson_charge", earned_at: t("2026-12-08 11:05"))
    evidence
    assert_select "dd", "S$80 · Tue 8 Dec 2026, 11:05 am"
    assert_select "dd", "no place was set"
    assert_no_match(/earning|76\.12/, response.body)
  end

  test "the coach's record that the student didn't show up is among the reports" do
    StudentNoShows.record(@lesson, now: t("2026-12-08 10:20"))
    evidence
    assert_select "td", "Tue 8 Dec 2026, 10:20 am"
    assert_select "td", "Student didn't show up, recorded by the coach"
  end

  test "with nothing recorded, each part says so, and no chat opening is logged" do
    evidence
    assert_response :ok
    assert_includes response.body, "HiCoach didn't write this lesson into anyone's calendar."
    assert_includes response.body, "Nobody reported weather, a no-show or a disagreement, and HiCoach changed nothing."
    assert_includes response.body, "No messages from 30 days before the booking until now."
    assert_equal 0, ChatOpening.count
  end

  test "a student's no-show report reads what came of it" do
    NoShowReport.create!(lesson: @lesson, reported_by: sarah, reported_at: t("2026-12-08 10:20"), status: "declined",
                         answered_at: t("2026-12-08 10:30"), answered_by: daniel)
    evidence
    assert_select "tr", text: /Coach didn't show up, reported by the student.*The coach said no/m
  end

  test "the Disputes list links each lesson's evidence; signed out, the page asks to sign in" do
    get admin_disputes_path
    assert_select "a[href=?]", evidence_admin_dispute_path(@dispute), "Evidence"

    delete admin_sign_in_path
    evidence
    assert_redirected_to admin_sign_in_path
  end

  test "a class place's dispute shows the class, the place, its history and the payer's chat, and no lesson reports" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-10T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    group_class = travel_to(t("2026-12-01 09:00")) do
      GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: t("2026-12-01 09:00")).call
    end
    place = group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "cancelled",
                                       cancelled_at: t("2026-12-09 20:00"), late_charge_cents: 6000, created_at: t("2026-12-02 09:00"))
    payment = CardPayment.create!(group_class_place: place, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged",
                                  amount_cents: 6000, charged_cents: 6000, intent_id: "int_class")
    class_dispute = CardDispute.create!(card_payment: payment, airwallex_id: "dst_class", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                        amount_cents: 6000, reason: "DUPLICATE", opened_at: t("2026-12-12 08:45"))
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    Message.create!(conversation: chat, sent_by: "student", sender: users(:lisa), body: "Chloe can't come on Thursday", created_at: t("2026-12-09 19:55"))

    # The Disputes page links to it while the dispute is open, and once it is over.
    get admin_disputes_path
    assert_select "a[href=?]", evidence_admin_dispute_path(class_dispute), "Evidence"
    class_dispute.update!(status: "WON")
    get admin_disputes_path
    assert_select "a[href=?]", evidence_admin_dispute_path(class_dispute), "Evidence"

    get evidence_admin_dispute_path(class_dispute)
    assert_response :ok
    assert_select "h1", "Evidence for a disputed group class"
    assert_select "a[href=?]", admin_group_class_path(group_class), "Beginners' clinic"
    [ "Thu 10 Dec 2026, 8:00 am to 9:00 am", "Kallang Tennis Centre", "Chloe", "Lisa", "Class not cancelled, left the class",
      "Wed 9 Dec 2026, 8:00 pm", "Late cancellation charge", "Class made", "Chloe can&#39;t come on Thursday" ].each do |text|
      assert_includes response.body, text
    end
    assert_select "h2", { text: "Reports", count: 0 }
    assert_equal [ chat.id ], ChatOpening.pluck(:conversation_id)

    group_class.update_columns(status: "taken")
    get evidence_admin_dispute_path(class_dispute)
    assert_includes css_select("dd").map { _1.text.strip }, "Another booking took the class's time, left the class"

    # Refunded at Airwallex for the bank's enquiry: on the evidence, and on the class's own page.
    class_dispute.update!(refunded_cents: 3000, refund_recorded_by: users(:nina), refund_recorded_at: t("2026-12-13 09:00"))
    [ evidence_admin_dispute_path(class_dispute), admin_group_class_path(group_class) ].each do |path|
      get path
      assert_match(/Given back at Airwallex\s*S\$30, for the bank's enquiry/, css_select("main").text.squish)
    end
  end

  test "every state of a class has its words on the evidence" do
    assert_equal GroupClass::STATUSES.sort, Admin::DisputeEvidence::CLASS_STATUSES.keys.sort
  end
end
