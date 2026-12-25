require "test_helper"
require_relative "admin_test_helper"

# The copy of somebody's data that staff make when they ask for it. What must not be in it matters most: the other side of
# a chat, another parent, somebody else's child, and what a coach wrote about them.
class AdminDataCopiesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)

  setup do
    @tom = User.create!(email: "tom@example.sg", name: "Tom Lee", whatsapp_number: "+6591239999", roles: [ "parent" ])
    [ lisa, @tom ].each { GuardianLink.find_or_create_by!(parent: _1, learner: learners(:chloe)) }
    @chat = Conversation.create!(coach_profile: daniel, person: lisa)
  end

  def write(from, body, sent_by:, **more) = Message.create!(conversation: @chat, sender: from, sent_by: sent_by, body: body, **more)

  # Asks for the copy of a person's data and returns the file.
  def copy_of(user)
    post admin_account_data_copy_path(user)
    assert_response :ok
    assert_match(/\Aattachment; filename="hicoach-copy-\d{4}-\d\d-\d\d\.html"/, response.headers["Content-Disposition"])
    assert_equal "no-store", response.headers["Cache-Control"]
    Nokogiri::HTML(response.body)
  end

  # The rows under a heading, each as its cells.
  def rows(file, title)
    heading = file.css("h2").find { _1.text == title }
    return heading.next_element.css("dt").map { [ _1.text, _1.next_element.text ] } if heading.next_element.name == "dl"

    heading.next_element.css("tbody tr").map { |row| row.css("td").map { _1.text.squish } }
  end

  test "a parent's copy holds their details, children, lessons, payments and what they wrote" do
    sign_in_approver
    card = give_card(lisa)
    taught = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
    paid = CardPayment.create!(lesson: taught, payer: lisa, payment_card: card, amount_cents: 8000, charged_cents: 8000, status: "charged",
                               intent_id: "int_1", settled_at: t("2026-12-08 11:01"))
    CardRefund.create!(card_payment: paid, amount_cents: 4000, status: "done", airwallex_id: "rfd_1")
    write(lisa, "Can Chloe come at <b>5</b>?", sent_by: "student", created_at: t("2026-12-07 09:00"))

    file = copy_of(lisa)
    assert_equal [ "Your details", "Your children", "Your lessons", "Your payments", "Messages you wrote" ], file.css("h2").map(&:text)
    assert_includes rows(file, "Your details"), [ "Email", "lisa.moh@example.sg" ]
    assert_includes rows(file, "Your details"), [ "Card", "Visa ending 4242, expires 12/2030" ]
    assert_equal [ [ "Chloe", "2017" ] ], rows(file, "Your children")
    assert_includes rows(file, "Your lessons"), [ "Tue 8 Dec 2026, 10:00 to 11:00 am", "Chloe", "Tennis", "Completed" ]
    assert_equal [ [ "Tue 8 Dec 2026, 11:01 am", "Lesson on Tue 8 Dec 2026, 10:00 am", "S$80", "Taken. S$40 went back", "Visa ending 4242" ] ], rows(file, "Your payments")
    assert_equal [ [ "Mon 7 Dec 2026, 9:00 am", "Can Chloe come at <b>5</b>?" ] ], rows(file, "Messages you wrote")
  end

  test "a parent's copy names nobody else and holds nothing anybody else wrote" do
    sign_in_approver
    create_confirmed(learner: :chloe, payer: @tom, status: "completed", starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"),
                     location_name: "Tom's condo", coach_private_note: "Lisa pays late", coach_note_for_student: "Bend the knees", title: "With Tom")
    cancelled = create_confirmed(learner: :chloe, payer: lisa, status: "cancelled", starts_at: t("2026-12-09 10:00"), ends_at: t("2026-12-09 11:00"))
    cancelled.create_cancellation!(reason: "coach", cancelled_by: daniel.user, cancelled_at: t("2026-12-08 10:00"), inside_window: false, note: "Seeing Priya instead")
    create_confirmed(learner: :priya, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    create_confirmed(learner: :alex, status: "completed", starts_at: t("2026-12-11 10:00"), ends_at: t("2026-12-11 11:00"))
    StudentNote.create!(coach_profile: daniel, learner: learners(:chloe), body: "Shy with strangers")
    write(daniel.user, "See you at five", sent_by: "coach")
    write(users(:marcus), "HiCoach here", sent_by: "staff")
    write(lisa, "Lesson with Daniel Reyes", sent_by: "student", card: "lesson")

    file = copy_of(lisa).text
    [ "Tom", "Daniel", "Reyes", "Priya", "Alex", "9999", "pays late", "knees", "Shy", "five", "HiCoach here", daniel.user.email, @tom.email ].each do |theirs|
      assert_not_includes file, theirs
    end
    assert_includes rows(Nokogiri::HTML(response.body), "Your lessons"), [ "Thu 10 Dec 2026, 10:00 to 11:00 am", "Somebody else", "Tennis", "Completed" ]
    assert_empty rows(Nokogiri::HTML(response.body), "Your lessons").select { _1.first.start_with?("Fri 11 Dec") }, "Alex's lesson, without a name"
    assert_includes rows(Nokogiri::HTML(response.body), "Your lessons"), [ "Wed 9 Dec 2026, 10:00 to 11:00 am", "Chloe", "Tennis", "Cancelled: by the coach" ]
  end

  test "a child the person is no longer a parent of isn't named, nor a lesson that others paid for" do
    sign_in_approver
    create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
    create_confirmed(learner: :chloe, payer: @tom, status: "completed", starts_at: t("2026-12-09 10:00"), ends_at: t("2026-12-09 11:00"))
    GuardianLink.where(parent: lisa).delete_all

    file = copy_of(lisa)
    assert_not_includes file.text, "Chloe"
    assert_includes file.text, "Tue 8 Dec 2026"
    assert_not_includes file.text, "Wed 9 Dec 2026"
  end

  test "a coach's copy holds their page, lessons taught, earnings and withdrawals, and no student" do
    sign_in_approver
    taught = create_confirmed(learner: :priya, status: "completed", starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"), student_note_for_coach: "My knee hurts")
    CoachEarning.create!(coach_profile: daniel, lesson: taught, amount_cents: 7612, source: "lesson_charge", earned_at: t("2026-12-08 11:00"))
    Withdrawal.create!(coach_profile: daniel, amount_cents: 7612, requested_at: t("2026-12-11 10:00"), paid_on: Date.new(2026, 12, 13), status: "paid")
    write(daniel.user, "Court 3 today", sent_by: "coach")
    write(lisa, "Thank you", sent_by: "student")
    write(daniel.user, "HiCoach has looked at this", sent_by: "staff")

    file = copy_of(daniel.user)
    assert_includes rows(file, "Lessons you taught"), [ "Tue 8 Dec 2026, 10:00 to 11:00 am", "Tennis", "Completed" ]
    assert_includes rows(file, "Your earnings"), [ "Tue 8 Dec 2026, 11:00 am", "A lesson", "S$76.12" ]
    assert_includes rows(file, "Your withdrawals"), [ "Fri 11 Dec 2026, 10:00 am", "S$76.12", "Paid" ]
    assert_equal [ "Court 3 today" ], rows(file, "Messages you wrote").map(&:last)
    [ "Priya", "Lisa", "knee", "Thank you" ].each { assert_not_includes file.text, _1 }
    assert_equal daniel, StaffAction.last.coach_profile
  end

  test "a coach's copy says that a class which is over has ended" do
    sign_in_approver
    [ 2.days.ago, 2.days.from_now ].each do |start|
      GroupClass.create!(coach_profile: daniel, sport: sports(:tennis), starts_at: start.beginning_of_hour, ends_at: start.beginning_of_hour + 1.hour, capacity: 4, min_students: 1,
                         location_name: "Kallang")
    end
    assert_equal %w[Open Ended], rows(copy_of(daniel.user), "Lessons you taught").select { _1.second == "Tennis, group class" }.map(&:last)
  end

  test "a lesson cancelled because an account was switched off says that HiCoach cancelled it, in both copies" do
    sign_in_approver
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "cancelled", starts_at: t("2026-12-09 10:00"), ends_at: t("2026-12-09 11:00"))
    lesson.create_cancellation!(reason: "account_switched_off", cancelled_at: t("2026-12-08 10:00"), inside_window: false)
    { lisa => "Your lessons", daniel.user => "Lessons you taught" }.each do |person, heading|
      file = copy_of(person)
      assert_includes rows(file, heading).map(&:last), "Cancelled: by HiCoach"
      assert_not_includes file.text, "switched off"
    end
  end

  test "every kind of earning has its words" do
    sign_in_approver
    CoachEarning::SOURCES.each { CoachEarning.create!(coach_profile: daniel, amount_cents: 100, source: _1, earned_at: t("2026-12-08 11:00")) }
    assert_equal CoachEarning::SOURCES.size, rows(copy_of(daniel.user), "Your earnings").map(&:second).uniq.size
  end

  test "who made a copy is kept, and only an approver can" do
    sign_in_staff("nur@hicoach.app", name: "Nur Aisyah")
    get admin_student_path(lisa)
    assert_select "#data-copy", /Only staff named to approve payouts can make one/
    assert_select "#data-copy button", count: 0
    assert_no_difference("StaffAction.count") { post admin_account_data_copy_path(lisa) }
    assert_redirected_to admin_student_path(lisa, anchor: "data-copy")
    assert_equal Admin::DataCopy::PEOPLE, flash[:alert]

    sam = sign_in_approver
    get admin_student_path(lisa)
    assert_select "#data-copy button", "Make a copy"
    assert_difference("StaffAction.count") { copy_of(lisa) }
    assert_equal [ sam, "Made a copy of the data of lisa.moh@example.sg" ], StaffAction.order(:created_at).last.then { [ _1.staff, _1.words ] }
  end

  test "nobody signed out, and no copy of somebody without a page in the panel" do
    post admin_account_data_copy_path(lisa)
    assert_redirected_to admin_sign_in_path
    sam = sign_in_approver
    assert_no_difference("StaffAction.count") { post admin_account_data_copy_path(sam) }
    assert_response :not_found
  end
end
