require "test_helper"
require_relative "admin_test_helper"

# Changing an upcoming lesson from the admin panel (spec, students piece, decided by Joshua on
# 9 Dec 2026): the Change link on the student's page, the form, and its answers.
class AdminLessonChangesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def lesson = lessons(:chloe_dec_19)
  def page = CGI.unescapeHTML(response.body)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  test "signed out, the form and the change ask to sign in" do
    get new_admin_lesson_change_path(lesson)
    assert_redirected_to admin_sign_in_path
    post admin_lesson_change_path(lesson), params: { date: "2026-12-18", time: "11:00", reason: "Agreed" }
    assert_redirected_to admin_sign_in_path
    assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at
  end

  test "from the student's page staff open the form and change the lesson" do
    sign_in_staff
    at_sample_time { get admin_student_path(lisa) }
    assert_includes page, new_admin_lesson_change_path(lesson)

    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_response :ok
    assert_includes page, "Chloe's tennis with Daniel Reyes"
    assert_includes page, %(value="2026-12-19")
    assert_includes page, %(value="11:00")
    assert_includes page, "This and later lessons of the weekly lesson"

    at_sample_time do
      post admin_lesson_change_path(lesson), params: { scope: "this_lesson", date: "2026-12-18", time: "11:00", minutes: "90",
                                                       reason: "Both agreed in WhatsApp" }
    end
    assert_redirected_to admin_student_path(lisa, anchor: "upcoming")
    assert_equal "The lesson is changed. Daniel Reyes and Lisa Moh are told.", flash[:notice]
    assert_equal [ t("2026-12-18 11:00"), t("2026-12-18 12:30") ], [ lesson.reload.starts_at, lesson.ends_at ]

    at_sample_time { get new_admin_lesson_change_path(lesson) }
    changed = "Sat 19 Dec 2026, 11:00 am to Fri 18 Dec 2026, 11:00 am; 1 h to 1 h 30 min."
    assert_select "#staff-changes li", text: /#{Regexp.escape(changed)}\s+Both agreed in WhatsApp/
    at_sample_time { get admin_lesson_path(lesson) }
    assert_select "#staff-changes li", text: /#{Regexp.escape(changed)}/
  end

  test "a lesson paid by someone with no student page goes back to the lesson" do
    StaffMember.create!(email: "lisa@hicoach.app", user: lisa)
    sign_in_staff
    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_select ".admin-back a[href='#{admin_lesson_path(lesson)}']", "← Lesson"

    at_sample_time { post admin_lesson_change_path(lesson), params: { scope: "this_lesson", date: "2026-12-18", time: "11:00", reason: "Agreed" } }
    assert_redirected_to admin_lesson_path(lesson)
    follow_redirect!
    assert_response :ok
    assert_includes page, "The lesson is changed. Daniel Reyes and Lisa Moh are told."
  end

  test "the form says which requests to move wait and that a new time closes them, before anything is saved" do
    sign_in_staff
    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_not_includes page, "waiting"

    [ [ lesson, "2026-12-20 11:00" ], [ lessons(:chloe_jan_2), "2027-01-03 11:00" ] ].each do |moved, to|
      RescheduleRequest.create!(lesson: moved, requested_by: lisa, scope: "this_lesson", new_starts_at: t(to), new_ends_at: t(to) + 1.hour)
    end
    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_select "h2", "Requests to move are waiting"
    items = css_select("section.admin-card li").map { _1.text.squish }
    assert_equal [ "Lisa Moh asked to move this lesson to Sun 20 Dec 2026, 11:00 am.",
                   "Lisa Moh asked to move the lesson on Sat 2 Jan 2027, 11:00 am to Sun 3 Jan 2027, 11:00 am. It closes only if you change this and later lessons." ], items
    assert_includes page, "A new place alone closes nothing."

    RescheduleRequest.where(lesson: lesson).update_all(scope: "all_later")
    at_sample_time { get new_admin_lesson_change_path(lesson) }
    assert_select "section.admin-card li", text: /this lesson to Sun 20 Dec 2026, 11:00 am, with the later lessons\./
  end

  test "the form says a longer lesson can be lost when the card says no" do
    sign_in_staff
    words = "If the card says no, the lesson is cancelled."
    give_card(lisa)
    with_payments { at_sample_time { get new_admin_lesson_change_path(lesson) } }
    assert_not_includes page, words, "credit pays for all of it"
    lesson.update!(reserved_credit_minutes: 0)
    with_payments { at_sample_time { get new_admin_lesson_change_path(lesson) } }
    assert_select "#lesson-change .admin-hint", text: /A longer lesson needs a bigger hold on Lisa Moh's card. #{words}/
  end

  test "the form says what can't be held when credit pays and there is no card" do
    sign_in_staff
    lisa.update!(airwallex_customer_id: "cus_lisa")
    with_payments { at_sample_time { get new_admin_lesson_change_path(lesson) } }
    assert_select "#lesson-change .admin-hint", text: /Lisa Moh has no card, so the card's part of a longer lesson can't be held: .* without it the lesson is cancelled on /
  end

  test "a time by when the card had to be there asks once, and the next press changes the lesson" do
    sign_in_staff
    lisa.update!(airwallex_customer_id: "cus_lisa")
    lesson.update!(reserved_credit_minutes: 0)
    typed = { scope: "this_lesson", date: "2026-12-12", time: "20:00", minutes: "60", reason: "Agreed" }
    with_payments do
      at_sample_time { post admin_lesson_change_path(lesson), params: typed }
      assert_response :unprocessable_entity
      assert_select ".admin-flash-error", text: /\ANothing is changed yet\. Lisa Moh has no card that works, .* press 'Change the lesson' again\.\z/
      assert_select "input[name=time][value='20:00']"
      assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at

      known = css_select("input[name=known]").sole["value"]
      at_sample_time { post admin_lesson_change_path(lesson), params: { **typed, known: known } }
    end
    assert_redirected_to admin_student_path(lisa, anchor: "upcoming")
    assert_equal t("2026-12-12 20:00"), lesson.reload.starts_at
  end

  test "a refusal says why and keeps what was typed, and nothing changes" do
    sign_in_staff
    at_sample_time do
      post admin_lesson_change_path(lesson), params: { scope: "all_later", date: "2026-12-25", time: "11:30", minutes: "90",
                                                       reason: "Agreed by phone" }
    end
    assert_response :unprocessable_entity
    assert_select ".admin-flash-error", text: "Not changed: Daniel Reyes is on holiday then."
    assert_select "input[name=scope][value=all_later][checked]"
    assert_select "input[name=scope][checked]", 1
    assert_select "input[name=date][value='2026-12-25']"
    assert_select "input[name=time][value='11:30']"
    assert_select "option[selected][value='90']"
    assert_select "input[name=reason][value='Agreed by phone']"

    # A day no calendar has isn't left out in silence, with only the new length made.
    at_sample_time { post admin_lesson_change_path(lesson), params: { date: "2026-12-32", time: "11:00", minutes: "90", reason: "Agreed" } }
    assert_response :unprocessable_entity
    said = css_select("[data-refused]").sole
    assert_equal [ "Pick a day and a time.", "#{admin_lesson_change_path(lesson)} ", "date" ], [ said.text, said["data-form"], said["data-field"] ]
    assert_equal t("2026-12-19 12:00"), lesson.reload.ends_at

    at_sample_time { post admin_lesson_change_path(lesson), params: { date: "2026-12-19", time: "11:00", minutes: "60", reason: "Agreed" } }
    assert_select ".admin-flash-error", text: "Change the day, time, length or place."
    assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at
  end

  test "a refused form asked for again at its own address opens, with what the panel said" do
    sign_in_staff
    refused = "http://www.example.com#{admin_lesson_change_path(lesson)}"
    post admin_lesson_change_path(lesson), params: { reason: " " }
    assert_response :unprocessable_entity
    post admin_lesson_change_path(SecureRandom.uuid), headers: { "Referer" => refused }
    2.times { follow_redirect! }
    assert_response :ok
    assert_select "[data-refused]", Admin::BaseController::GONE
    assert_select "form[action='#{admin_lesson_change_path(lesson)}']", 1
  end

  test "a refusal keeps the place that was picked, and a wrong or old pick is dropped" do
    sign_in_staff
    with_places do
      ticket = Places::Ticket.for(Places.suggest("kallang tennis").first)
      typed = { date: "2026-12-25", time: "11:00", reason: "Agreed", place_session: "typing-1", location_detail: "Court 3" }
      at_sample_time { post admin_lesson_change_path(lesson), params: typed.merge(place_ticket: ticket) }
      assert_select "#place-picked", text: "New place: Kallang Tennis Centre"
      assert_select "input[name=place_ticket][value='#{ticket}']"
      assert_select "label:not([hidden]) input[name=location_detail][value='Court 3']"
      assert_select "input[name=place_session][value='typing-1']"

      at_sample_time { post admin_lesson_change_path(lesson), params: typed.merge(place_ticket: "made-up") }
      assert_response :unprocessable_entity
      assert_select "#place-picked", text: /New place/, count: 0
      assert_select "input[name=place_ticket][value='made-up']", 0
    end
  end

  # The form's own boxes, as the browser sends them, with what staff typed over them.
  def send_form(**typed)
    boxes = css_select("#lesson-change input[name], #lesson-change select").reject { _1["type"] == "radio" && !_1["checked"] }
    sent = boxes.to_h { |box| [ box["name"], box.name == "select" ? box.at_css("[selected]")["value"] : box["value"] ] }
    post admin_lesson_change_path(lesson), params: sent.merge(typed.stringify_keys)
  end

  test "a page from before somebody moved the lesson puts nothing back: it says what the lesson is now, and keeps what was typed" do
    sign_in_staff
    travel_to t("2026-12-12 08:45")
    get new_admin_lesson_change_path(lesson)
    lesson.move_to!(t("2026-12-19 15:00"), t("2026-12-19 16:00"), by: users(:daniel))

    assert_no_difference("LessonChange.count") { send_form(minutes: "90", reason: "Agreed") }
    assert_equal "This lesson was changed while the page was open. It is now on Sat 19 Dec, 3:00 pm, 1 h long. " \
                 "Your change wasn't made: check the page, then send it again.", css_select("[data-refused]").text
    assert_equal t("2026-12-19 15:00"), lesson.reload.starts_at

    send_form
    assert_equal [ t("2026-12-19 15:00"), t("2026-12-19 16:30") ], [ lesson.reload.starts_at, lesson.ends_at ]
  end

  test "a new place with its distance charge, or only a new court, is said in words" do
    sign_in_staff
    was = { starts_at: t("2026-12-19 11:00").iso8601, ends_at: t("2026-12-19 12:00").iso8601, location_name: "Condo court", surcharge_cents: 0 }
    [ { location_name: "Kallang Tennis Centre", surcharge_cents: 3000 }, {} ].each do |new|
      LessonChange.create!(lesson: lesson, staff: users(:lisa), scope: "this_lesson", reason: "Agreed", was: was, became: was.merge(new))
    end
    at_sample_time { get admin_lesson_path(lesson) }
    assert_select "#staff-changes li", text: /Condo court to Kallang Tennis Centre; distance charge S\$0 to S\$30\./
    assert_select "#staff-changes li", text: /: *\s*the court or meeting point\./
  end

  test "place search answers staff with suggestions and tickets" do
    sign_in_staff
    with_places do
      post admin_places_path, params: { q: "kallang tennis", session: "typing-1" }, as: :json
      assert_response :ok
      assert_equal [ "Kallang Tennis Centre" ], response.parsed_body["suggestions"].map { _1["name"] }
      assert response.parsed_body["suggestions"].first["ticket"].present?
    end
    post admin_places_path, params: { q: "kallang tennis" }, as: :json
    assert_response :service_unavailable
  end
end
