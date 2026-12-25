require "test_helper"
require_relative "admin_test_helper"

# "Phone notices" on a coach's and a student's page (slice 8, piece 3): the phones the app is signed in
# on, never their tokens, and the last pushes with what each said and what became of it.
class AdminPhoneNoticesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include ActiveJob::TestHelper

  setup { sign_in_staff }

  def section = Nokogiri::HTML(response.body).at_css("#phone-notices")

  # Each row's cells, as text.
  def cells(table) = section.css("#{table} tbody tr").map { |row| row.css("td").map { _1.text.squish } }

  test "a coach's page lists the phones without their tokens, and the last pushes" do
    daniel = users(:daniel)
    iphone = travel_to(t("2026-12-12 08:00")) { give_phone(daniel, platform: "ios") }
    android = travel_to(t("2026-12-12 08:30")) { give_phone(daniel, platform: "android", allows_notifications: false) }
    with_push do
      travel_to(t("2026-12-12 08:45")) do
        perform_enqueued_jobs { Notify.record(user: daniel, kind: "booking_requested", lesson: lessons(:priya_request)) }
      end
    end
    PushMessage.create!(user: daniel, notification: Notification.create!(user: daniel, kind: "rain_before_lesson"),
                        kind: "rain_before_lesson", title: "Rain near Farrer Park Tennis Centre in the last hour",
                        body: "Before your 9:00 am lesson with Marcus Tan.", address: "/lessons/1", alarm: false, outcome: "failed",
                        answer: "404 UNREGISTERED Requested entity was not found.", created_at: t("2026-12-12 08:50"))

    get "/admin/coaches/#{coach_profiles(:daniel).id}"

    assert_response :ok
    assert_equal [ [ "Android", "2.0.0 (41)", "Turned off on the phone", "Sat 12 Dec 2026, 8:30 am" ],
                   [ "iPhone", "2.0.0 (41)", "Allowed", "Sat 12 Dec 2026, 8:00 am" ] ], cells("#phones")
    assert_equal [ [ "Sat 12 Dec 2026, 8:50 am", "Rain in the last hour", "Rain near Farrer Park Tennis Centre in the last hourBefore your 9:00 am lesson with Marcus Tan.",
                     "Failed404 UNREGISTERED Requested entity was not found. That phone is no longer signed in." ],
                   [ "Sat 12 Dec 2026, 8:45 am", "Booking requestAlarm", "Booking requestPriya Lim asked for a lesson on Tue 15 Dec, 6:00 pm.",
                     "Sentprojects/fake/messages/1" ] ],
                 cells("#pushes")
    assert_not_includes response.body, iphone.token
    assert_not_includes response.body, android.token
  end

  test "a student's page shows the section too, and says when there is nothing yet" do
    get "/admin/students/#{users(:priya).id}"

    assert_response :ok
    assert_equal "Phone notices No phone has the app signed in. No pushes yet.", section.text.squish
  end

  test "a chat message's push names who wrote it, not what they wrote, and links to the chat" do
    give_phone(users(:daniel))
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    with_push do
      travel_to(t("2026-12-12 08:45")) do
        perform_enqueued_jobs { Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Chloe is unwell today, sorry.").call }
      end
    end

    get "/admin/coaches/#{coach_profiles(:daniel).id}"

    assert_equal [ "Sat 12 Dec 2026, 8:45 am", "Chat message",
                   "Lisa MohA chat message. Its words aren't kept here: open the chat to read them.", "Sentprojects/fake/messages/1" ],
                 cells("#pushes").sole
    assert_not_includes section.text, "unwell"
    assert_equal "/admin/chats/#{chat.id}", section.at_css("#pushes a")["href"]
  end

  test "every kind of push has a name in words, the app's own title where it always has the same one" do
    kinds = Notification::KINDS + PushMessage::TIMED_KINDS + [ Push::ChatWords::KIND ]
    assert_equal kinds.sort, Admin::NoticeNames::NAMES.keys.sort
    { "class_left" => "Class place cancelled", "reschedule_lapsed" => "Lesson not moved", "payout_failed" => "Withdrawal not paid",
      "briefing" => "Daily briefing" }.each { |kind, name| assert_equal name, Admin::NoticeNames.of(kind) }
    assert_equal "Something new", Admin::NoticeNames.of("something_new")
  end

  test "a push that was too late to be useful says it wasn't sent" do
    PushMessage.create!(user: users(:priya), push_device: give_phone(users(:priya)),
                        notification: Notification.create!(user: users(:priya), kind: "reschedule_proposed"),
                        kind: "reschedule_proposed", title: "Daniel asked to move a lesson",
                        body: "Daniel asked to move your lesson.", address: "/my/lessons/1", alarm: false, outcome: "expired")

    get "/admin/students/#{users(:priya).id}"

    assert_equal "Not sent: it was too late to be useful", cells("#pushes").sole.last
  end

  test "a push recorded only says nothing left the server" do
    phone = give_phone(users(:priya))
    PushMessage.create!(user: users(:priya), push_device: phone, notification: Notification.create!(user: users(:priya), kind: "reschedule_proposed"),
                        kind: "reschedule_proposed", title: "Daniel asked to move a lesson",
                        body: "Daniel asked to move your lesson.", address: "/my/lessons/1", alarm: false, outcome: "recorded_only")

    get "/admin/students/#{users(:priya).id}"

    assert_equal [ "Daniel asked to move a lessonDaniel asked to move your lesson.",
                   "Recorded only: this server has no Firebase project yet, so nothing was sent" ], cells("#pushes").sole.last(2)
  end

  test "an urgent email left out because the push reached the phone says so under that push (piece 11)" do
    marcus = users(:marcus)
    give_phone(marcus)
    with_push do
      travel_to(t("2026-12-12 08:45")) do
        Notify.record(user: marcus, kind: "lesson_unpaid", lesson: lessons(:marcus_today), data: { amount_cents: 8000 })
        perform_enqueued_jobs(only: PushJob)
        travel Emails::Urgent::PUSH_WAIT
        perform_enqueued_jobs(only: UrgentEmailJob)
      end
    end

    get "/admin/students/#{marcus.id}"

    assert_equal "Sentprojects/fake/messages/1 Email not sent: the push reached their phone.", cells("#pushes").sole.last
  end

  test "what waits on the coach's answer, with each one's last and next reminder (slice 8, piece 6)" do
    travel_to(t("2026-12-14 08:00")) { Reminders::Run.new(now: Time.current).call }

    travel_to(t("2026-12-14 08:30")) { get "/admin/coaches/#{coach_profiles(:daniel).id}" }

    assert_equal [ [ "Booking request for James Wu's lesson on Tue 15 Dec, 6:00 pm", "Mon 14 Dec 2026, 8:00 am", "Mon 14 Dec 2026, 10:00 am" ],
                   [ "Booking request for Priya Lim's lesson on Tue 15 Dec, 6:00 pm", "Mon 14 Dec 2026, 8:00 am", "Mon 14 Dec 2026, 9:00 am" ],
                   [ "Weekly lesson request from Sarah Koh, from Wed 16 Dec, 7:00 pm", "Mon 14 Dec 2026, 8:00 am", "Mon 14 Dec 2026, 8:00 pm" ] ],
                 cells("#waiting-reminders")
    assert_nil section.at_css(".admin-hint")
  end

  test "a snooze holds the next reminder until it ends, and says so" do
    coach_profiles(:daniel).update!(requests_snoozed_until: t("2026-12-14 08:45"))

    travel_to(t("2026-12-14 08:30")) { get "/admin/coaches/#{coach_profiles(:daniel).id}" }

    assert_equal [ "Mon 14 Dec 2026, 8:45 am" ] * 3, cells("#waiting-reminders").map(&:last)
    assert_equal [ "None yet" ] * 3, cells("#waiting-reminders").map(&:second)
    assert_equal "Snoozed until Mon 14 Dec 2026, 8:45 am: their reminders wait until then.", section.at_css(".admin-hint").text.squish
  end

  # Slice 8, piece 7. Lisa pays for Chloe's lesson with Daniel on Sat 19 Dec at 11:00 am (a 24-hour window);
  # Daniel has Ravi Nair at 7:00 pm on Mon 14 Dec and nothing confirmed on Tue 15 Dec.
  test "a student's next lesson reminder, and a coach's next daily briefing" do
    give_phone(users(:lisa))
    give_phone(users(:daniel))

    travel_to(t("2026-12-14 10:00")) { get "/admin/students/#{users(:lisa).id}" }
    assert_equal "Next lesson reminder: Thu 17 Dec 2026, 11:00 am, about Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am.",
                 section.at_css("#next-lesson-reminder").text.squish

    travel_to(t("2026-12-13 10:00")) { get "/admin/coaches/#{coach_profiles(:daniel).id}" }
    assert_equal "Next daily briefing: Sun 13 Dec 2026, 8:00 pm, saying “Tomorrow: 1 lesson, at 7:00 pm”.", section.at_css("#next-briefing").text.squish

    # Word for word what the phone gets, with what it says of a lesson that has no place.
    Lesson.where(coach_profile: coach_profiles(:daniel), starts_at: t("2026-12-14 19:00")).sole.update!(location_name: nil)
    travel_to(t("2026-12-13 10:00")) { get "/admin/coaches/#{coach_profiles(:daniel).id}" }
    assert_equal "Next daily briefing: Sun 13 Dec 2026, 8:00 pm, saying “Tomorrow: 1 lesson, at 7:00 pm. No place agreed yet.”.",
                 section.at_css("#next-briefing").text.squish

    travel_to(t("2026-12-13 20:00")) { Reminders::Briefing.new(now: Time.current).call }
    travel_to(t("2026-12-13 20:30")) { get "/admin/coaches/#{coach_profiles(:daniel).id}" }
    assert_equal "Next daily briefing: none at Mon 14 Dec 2026, 8:00 pm, as nothing is booked for Tue 15 Dec.",
                 section.at_css("#next-briefing").text.squish

    coach_profiles(:daniel).update!(daily_briefing: false)
    travel_to(t("2026-12-13 10:00")) { get "/admin/coaches/#{coach_profiles(:daniel).id}" }
    assert_equal "Daily briefing: turned off by the coach.", section.at_css("#next-briefing").text.squish
  end

  test "once a lesson reminder has gone, the next one is shown" do
    give_phone(users(:lisa))
    travel_to(t("2026-12-17 11:00")) { Reminders::Coming.new(now: Time.current).call }

    travel_to(t("2026-12-17 11:30")) { get "/admin/students/#{users(:lisa).id}" }

    assert_nil section.at_css("#next-lesson-reminder")
    travel_to(t("2026-12-29 10:00")) { get "/admin/students/#{users(:lisa).id}" }
    assert_equal "Next lesson reminder: Thu 31 Dec 2026, 11:00 am, about Chloe's lesson with Daniel on Sat 2 Jan, 11:00 am.",
                 section.at_css("#next-lesson-reminder").text.squish
  end
end
