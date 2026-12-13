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
    PushMessage.create!(user: daniel, kind: "rain_before_lesson", title: "Rain near Farrer Park Tennis Centre in the last hour",
                        body: "Before your 9:00 am lesson with Marcus Tan.", address: "/lessons/1", alarm: false, outcome: "failed",
                        answer: "404 UNREGISTERED Requested entity was not found.", created_at: t("2026-12-12 08:50"))

    get "/admin/coaches/#{coach_profiles(:daniel).id}"

    assert_response :ok
    assert_equal [ [ "Android", "2.0.0 (41)", "Turned off on the phone", "Sat 12 Dec 2026, 8:30 am" ],
                   [ "iPhone", "2.0.0 (41)", "Allowed", "Sat 12 Dec 2026, 8:00 am" ] ], cells("#phones")
    assert_equal [ [ "Sat 12 Dec 2026, 8:50 am", "Rain before lesson", "Rain near Farrer Park Tennis Centre in the last hourBefore your 9:00 am lesson with Marcus Tan.",
                     "Failed404 UNREGISTERED Requested entity was not found. That phone is no longer signed in." ],
                   [ "Sat 12 Dec 2026, 8:45 am", "Booking requestedAlarm", "Booking requestPriya Lim asked for a lesson on Tue 15 Dec, 6:00 pm.",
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

  test "a push recorded only says nothing left the server" do
    phone = give_phone(users(:priya))
    PushMessage.create!(user: users(:priya), push_device: phone, kind: "reschedule_proposed", title: "Daniel asked to move a lesson",
                        body: "Daniel asked to move your lesson.", address: "/my/lessons/1", alarm: false, outcome: "recorded_only")

    get "/admin/students/#{users(:priya).id}"

    assert_equal [ "Daniel asked to move a lessonDaniel asked to move your lesson.",
                   "Recorded only: this server has no Firebase project yet, so nothing was sent" ], cells("#pushes").sole.last(2)
  end
end
