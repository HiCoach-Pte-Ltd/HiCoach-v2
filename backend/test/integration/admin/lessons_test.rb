require "test_helper"
require_relative "admin_test_helper"

# Lessons and response times in the admin panel (Joshua, 9 Dec 2026).
class AdminLessonsPagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  test "History has the column Took, and its line about the night, only when a step took time" do
    travel_to t("2026-12-12 11:00")
    sign_in_staff
    lesson = create_confirmed(learner: :priya, starts_at: t("2026-12-20 08:00"), ends_at: t("2026-12-20 09:00"))
    LessonEvent.record!(lesson, "made", at: t("2026-12-12 10:00"), user: users(:priya))
    history = -> { get admin_lesson_path(lesson); [ css_select("[aria-label=History] th").map(&:text), response.body.include?("leaves out 10 pm to 10 am") ] }
    assert_equal [ [ "When", "What happened", "Who" ], false ], history.()
    LessonEvent.record!(lesson, "accepted", at: t("2026-12-12 10:20"), user: users(:daniel))
    assert_equal [ [ "When", "What happened", "Who", "Took" ], true ], history.()
    assert_includes css_select("[aria-label=History] td:nth-child(4)").map(&:text), "20 min"
  end

  test "signed out, the pages ask to sign in" do
    get admin_lessons_path
    assert_redirected_to admin_sign_in_path
    get admin_response_times_path
    assert_redirected_to admin_sign_in_path
  end

  test "finding a student's lessons and opening one's history" do
    lesson = create_request(learner: :marcus, starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
    travel_to(t("2026-12-11 09:45")) { Requests::AcceptBooking.new(coach_profiles(:daniel), lesson, now: Time.current).call }
    sign_in_staff

    get admin_lessons_path(q: "Marcus")
    assert_response :ok
    assert_includes response.body, admin_lesson_path(lesson)

    get admin_lesson_path(lesson)
    assert_response :ok
    assert_includes response.body, "Booking asked for"
    assert_includes response.body, "Coach accepted"
    assert_includes response.body, "45 min"
  end

  test "a day finds an older lesson the latest 50 leave out, and lists everyone's when no name is typed" do
    sign_in_staff
    old = create_confirmed(learner: :marcus, starts_at: t("2026-03-03 19:00"), ends_at: t("2026-03-03 20:00"),
                           status: "completed", created_at: t("2026-03-01 09:00"))
    Admin::LessonsController::SHOWN.times do |i|
      create_confirmed(learner: :marcus, starts_at: t("2027-02-01 19:00") + i.days, ends_at: t("2027-02-01 20:00") + i.days)
    end
    get admin_lessons_path(q: "Marcus")
    assert_select "a[href=?]", admin_lesson_path(old), 0
    assert_select ".admin-hint", /\AThe newest 50 of \d+ are shown. Pick a day to find an older one.\z/

    get admin_lessons_path(q: "Marcus", day: "2026-03-03")
    assert_select "a[href=?]", admin_lesson_path(old)
    assert_select "h2", "Lessons on 3 Mar 2026"
    assert_select "input[name=day][value='2026-03-03']"
    earlier = create_confirmed(learner: :priya, starts_at: t("2026-03-03 08:00"), ends_at: t("2026-03-03 09:00"), status: "completed")
    get admin_lessons_path(day: "2026-03-03")
    assert_equal [ earlier, old ].map { admin_lesson_path(_1) }, css_select("[aria-label=Lessons] tbody td:nth-child(2) a").map { _1["href"] }, "in the order of the day"
    get admin_lessons_path(q: "Lisa", day: "2026-03-03")
    assert_select ".admin-empty", "No lesson or class matches “Lisa” on 3 Mar 2026."
    [ "yesterday", "9" * 200 ].each do |typed|
      get admin_lessons_path(day: typed)
      assert_response :ok
    end
  end

  test "a student who waits for a place in a class finds it, as one who has a place does" do
    klass = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-18 08:00"), ends_at: t("2026-12-18 09:00"),
                               capacity: 2, min_students: 1, status: "open", location_name: "Kallang Tennis Centre")
    klass.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    GroupClassWait.create!(group_class: klass, learner: learners(:marcus), payer: users(:marcus), status: "waiting")
    sign_in_staff
    { "Chloe" => 1, "Marcus" => 1, "Priya" => 0 }.each do |name, found|
      get admin_lessons_path(q: name)
      assert_select "a[href=?]", admin_group_class_path(klass), found, name
    end
  end

  test "a lesson and a group class link to the pages of the people in them" do
    sign_in_staff
    get admin_lesson_path(lessons(:chloe_dec_19))
    assert_select ".admin-hint a[href=?]", admin_coach_path(coach_profiles(:daniel)), "Daniel Reyes"
    assert_select ".admin-hint a[href=?]", admin_student_path(users(:lisa)), "Lisa Moh"
  end

  test "someone on the staff list has no page of their own, so only their name shows" do
    sam = sign_in_staff
    lesson = lessons(:chloe_dec_19)
    lesson.update_columns(payer_id: sam.id)
    get admin_lesson_path(lesson)
    assert_select ".admin-hint", /paid by Sam Staff/
    assert_select ".admin-hint a", text: "Sam Staff", count: 0
  end

  test "a lesson's page shows what was reported about it" do
    lesson = lessons(:chloe_dec_19)
    sign_in_staff
    get admin_lesson_path(lesson)
    assert_includes response.body, "Nobody reported weather, a no-show or a disagreement."
    assert_select "p.admin-hint", /Sat 19 Dec 2026, [^·]+ · #{lesson.location_name} · Confirmed · paid by/
    lesson.update_columns(location_name: nil)
    get admin_lesson_path(lesson)
    assert_select "p.admin-hint", /Sat 19 Dec 2026, [^·]+ · Confirmed · paid by/

    NoShowReport.create!(lesson: lesson, reported_by: users(:lisa), reported_at: lesson.starts_at + 20.minutes)
    get admin_lesson_path(lesson)
    assert_select "td", "Coach didn't show up, reported by the student"
    assert_select "td", "The coach hasn't answered yet"
  end

  test "a booked lesson that hasn't started links to changing it, and a past one doesn't" do
    sign_in_staff
    lesson = lessons(:chloe_dec_19)
    travel_to(t("2026-12-12 08:45")) { get admin_lesson_path(lesson) }
    assert_select "a[href='#{new_admin_lesson_change_path(lesson)}']", text: "Change the day, length or place"
    travel_to(t("2026-12-19 11:30")) { get admin_lesson_path(lesson) }
    assert_select "a[href='#{new_admin_lesson_change_path(lesson)}']", 0
  end

  def money_lesson(**attributes)
    create_confirmed(learner: :chloe, payer: users(:lisa), status: "completed",
                     starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"), **attributes)
  end

  def money_section
    CGI.unescapeHTML(response.body[/<section class="admin-card" id="money">.*?<\/section>/m].to_s.gsub(/<[^>]+>/, " "))
  end

  test "a lesson paid by card shows what was charged and what the coach earned" do
    lesson = money_lesson
    CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged",
                        amount_cents: 8000, charged_cents: 8000, intent_id: "int_money", settled_at: t("2026-12-10 11:05"))
    CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, amount_cents: 7612, source: "lesson_charge",
                         earned_at: t("2026-12-10 11:05"))
    sign_in_staff
    get admin_lesson_path(lesson)
    assert_response :ok
    assert_match(/Charged to the card\s*S\$80\b/, money_section)
    assert_match(/Coach's earning\s*S\$76\.12/, money_section)
    assert_no_match(/Owed|Held on the card/, money_section)
    assert_match(/S\$80\s+· Thu 10 Dec 2026, 11:05 am/, money_section, "when the card was charged")
  end

  test "a debt a staff member settled says who did it and when" do
    lesson = money_lesson
    UnpaidCharge.create!(lesson: lesson, payer: users(:lisa), amount_cents: 8000, reason: "card_declined",
                         paid_at: t("2026-12-10 15:00"), paid_to: "hicoach", marked_paid_by: users(:marcus))
    sign_in_staff
    get admin_lesson_path(lesson)
    assert_match(/paid to HiCoach outside the app\s+· Thu 10 Dec 2026, 3:00 pm, #{users(:marcus).name}/, money_section)
  end

  test "a lesson paid with credit shows the credit and no card amount" do
    sign_in_staff
    get admin_lesson_path(money_lesson(reserved_credit_minutes: 60))
    assert_match(/Paid with credit\s*1 h/, money_section)
    assert_no_match(/Charged to the card/, money_section)
  end

  test "a refunded lesson shows what went back to the card and what came off the coach" do
    lesson = money_lesson
    payment = CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged",
                                  amount_cents: 8000, charged_cents: 8000, intent_id: "int_refunded", settled_at: t("2026-12-10 11:05"))
    CardRefund.create!(card_payment: payment, amount_cents: 8000, status: "done", request_id: "refund-1")
    CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, amount_cents: 7612, source: "lesson_charge", earned_at: t("2026-12-10 11:05"))
    CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, amount_cents: -8000, source: "refund", earned_at: t("2026-12-12 09:00"))
    sign_in_staff
    get admin_lesson_path(lesson)
    assert_match(/Given back to the card\s*S\$80, sent to the card/, money_section)
    assert_match(/Off the coach after HiCoach's decision\s*-S\$80\b/, money_section)
    assert_match(/Coach's earning in all\s*-S\$3\.88/, money_section)
  end

  test "money goes back from a lesson's page once the 48 hours are over, by staff who approve payouts" do
    with_payments do |fake|
      lesson = money_lesson
      CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "charged",
                          amount_cents: 8000, charged_cents: 8000, intent_id: "int_late", settled_at: t("2026-12-10 11:05"))
      travel_to t("2026-12-12 10:59")
      StaffMember.create!(email: "lee@hicoach.app", approves_payouts: true)
      sign_in_staff
      get admin_lesson_path(lesson)
      assert_not_includes response.body, "Give money back"

      travel_to t("2026-12-12 11:00")
      get admin_lesson_path(lesson)
      assert_select "#give-back p", "Only staff named to approve payouts can give money back. Ask lee@hicoach.app."
      assert_select "form[action=?]", admin_lesson_give_back_path(lesson), count: 0
      post admin_lesson_give_back_path(lesson), params: { minutes: 60, words: "The coach left early." }
      assert_equal 0, CardRefund.count

      sign_in_approver
      get admin_lesson_path(lesson)
      assert_select "#give-back option", text: "1 h (all of it): S$80 to Lisa's card"
      # The question starts with the choice that was picked, so with its amount.
      assert_equal "{minutes}? HiCoach pays it, it is final, and both sides are told.", css_select("#give-back form").sole["data-ask"]
      fake.down = true
      post admin_lesson_give_back_path(lesson), params: { minutes: 60, words: "The coach left early." }
      assert_equal "Airwallex can't be reached just now, so nothing is given back yet. Try again in a few minutes.", flash[:alert]
      assert_equal 0, CardRefund.count
      fake.down = false
      post admin_lesson_give_back_path(lesson), params: { minutes: 60, words: "The coach left early." }
      follow_redirect!
      text = CGI.unescapeHTML(response.body)
      [ "S$80 goes back to the card, and HiCoach pays it. Both sides are told.", "Money given back by HiCoach", "The coach left early." ]
        .each { assert_includes text, _1 }
      assert_not_includes text, "Give money back"
      assert_equal 8000, CardRefund.sole.amount_cents

      CardRefund.sole.update!(status: "failed", failure_reason: "The card is closed")
      get admin_disagreements_path
      assert_match(/The card is closed/, response.body)
      assert_includes response.body, "HiCoach pays it."
    end
  end

  test "an unpaid lesson shows what is owed, and a held one what is held" do
    owed = money_lesson
    UnpaidCharge.create!(lesson: owed, payer: users(:lisa), amount_cents: 8000, reason: "issuer_declined")
    held = money_lesson(status: "confirmed", starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
    CardPayment.create!(lesson: held, payer: users(:lisa), payment_card: give_card(users(:lisa)), status: "held",
                        amount_cents: 8000, intent_id: "int_held", held_at: t("2026-12-14 10:00"))
    sign_in_staff
    get admin_lesson_path(owed)
    assert_match(/Owed\s*S\$80 \(the card was declined, Airwallex says: issuer declined\)/, money_section)
    get admin_lesson_path(held)
    assert_match(/Held on the card\s*S\$80\b/, money_section)
  end

  def refused(lesson, card, at:, **more)
    CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: card, status: "failed", amount_cents: 8000,
                        failure_code: "insufficient_funds", settled_at: at, created_at: at, **more)
  end

  test "a card from the old app that was declined: when, why, and by when the lesson needs another" do
    travel_to t("2026-12-14 09:00")
    lesson = money_lesson(status: "confirmed", starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
    card = give_card(users(:lisa))
    V1Import.create!(v1_table: "payment_methods", v1_id: SecureRandom.uuid, v2_table: "payment_cards", v2_id: card.id, created_at: t("2026-12-10 08:00"))
    refused(lesson, card, at: t("2026-12-13 08:45"))
    sign_in_staff
    with_payments { get admin_lesson_path(lesson) }
    assert_match(/The card didn't go through\s*S\$80, Airwallex says: insufficient funds\s*· Sun 13 Dec 2026, 8:45 am\s*Another card is needed\s*by Thu 17 Dec, 10:00 am, or the lesson is cancelled/, money_section)
    assert_not_includes money_section, "No money is recorded"
    assert_select "#money a[href=?]", admin_student_path(users(:lisa), anchor: "payments"), "Every try on the card: #{users(:lisa).name}'s payments"
    get admin_student_path(users(:lisa))
    assert_select "#payments"

    # The next day's try got no answer yet: the lines stay.
    refused(lesson, card, at: t("2026-12-14 08:45"), status: "starting", failure_code: nil, settled_at: nil)
    with_payments { get admin_lesson_path(lesson) }
    assert_includes money_section, "Another card is needed"
  end

  test "a foreign card is HiCoach's own no, not the bank's" do
    travel_to t("2026-12-14 09:00")
    lesson = money_lesson(status: "confirmed", starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
    refused(lesson, give_card(users(:lisa)), at: t("2026-12-13 08:45"), failure_code: Payments::Sync::NOT_SINGAPORE)
    sign_in_staff
    get admin_lesson_path(lesson)
    assert_match(/The card didn't go through\s*S\$80, not issued in Singapore, so HiCoach doesn't take it/, money_section)
    get admin_student_path(users(:lisa))
    assert_includes CGI.unescapeHTML(response.body), "Didn't go through: not taken, not issued in Singapore, so HiCoach doesn't take it"
    assert_not_includes response.body, "Airwallex says"
  end

  test "a declined card has no line once another try holds the money, or once the lesson is off" do
    travel_to t("2026-12-14 09:00")
    lesson = money_lesson(status: "confirmed", starts_at: t("2026-12-18 10:00"), ends_at: t("2026-12-18 11:00"))
    card = give_card(users(:lisa))
    refused(lesson, card, at: t("2026-12-13 08:45"))
    sign_in_staff
    held = refused(lesson, card, at: t("2026-12-13 09:45"), status: "held", failure_code: nil, settled_at: nil, held_at: t("2026-12-13 09:45"), intent_id: "int_second")
    get admin_lesson_path(lesson)
    assert_match(/Held on the card\s*S\$80\b/, money_section)
    assert_not_includes money_section, "The card didn't go through"

    held.destroy!
    lesson.update!(status: "cancelled")
    Cancellation.create!(lesson: lesson, reason: "failed_hold", inside_window: false)
    get admin_lesson_path(lesson)
    assert_not_includes money_section, "The card didn't go through"
    assert_includes money_section, "Every try on the card"
  end

  test "a lesson with no money recorded says so" do
    sign_in_staff
    get admin_lesson_path(lessons(:priya_next_sunday))
    assert_includes money_section, "No money is recorded for this lesson yet."
  end

  test "a lesson made before the history began shows when it was made" do
    sign_in_staff
    get admin_lesson_path(lessons(:priya_next_sunday))
    assert_response :ok
    assert_includes response.body, "Made before HiCoach began recording each step"
  end

  test "nothing matches" do
    sign_in_staff
    get admin_lessons_path(q: "Nobody at all")
    assert_includes response.body, "No lesson or class matches"
  end

  test "the response times page" do
    travel_to t("2026-12-12 09:00")
    sign_in_staff
    get admin_response_times_path
    assert_response :ok
    assert_includes response.body, "Coach answers a booking"
    assert_includes response.body, "Other side sees a cancellation"

    # A coach's name opens their page.
    create_request(learner: :marcus, starts_at: 5.days.from_now, ends_at: 5.days.from_now + 1.hour, created_at: 2.hours.ago)
    get admin_response_times_path
    assert_select "tbody a[href=?]", admin_coach_path(coach_profiles(:daniel)), "Daniel Reyes"
  end

  test "why a lesson was cancelled reads as words on its page and on the student's" do
    sign_in_staff
    lesson = lessons(:chloe_dec_19)
    lesson.update!(status: "cancelled")
    Cancellation.create!(lesson: lesson, reason: "no_answer_from_student", inside_window: false)
    get admin_student_path(users(:lisa))
    assert_select "td", "Cancelled: the student didn't answer in time"

    LessonEvent.record!(lesson, "cancelled", data: { reason: "coach", detail: "unwell" })
    LessonEvent.record!(lesson, "made", data: { status: "confirmed", created_via: "coach_confirmed" })
    get admin_lesson_path(lesson)
    assert_select "td", "Cancelled (by the coach: Sick)"
    assert_select "td", "Lesson made (booked by the coach)"
  end
end
