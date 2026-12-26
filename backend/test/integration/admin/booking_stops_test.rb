require "test_helper"
require_relative "admin_test_helper"

# Stopping a student booking from their page in the admin panel, and lifting it (spec, "Admin panel
# sign-in", students piece, decided by Joshua on 9 Dec 2026).
class AdminBookingStopsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def page = CGI.unescapeHTML(response.body)

  test "signed out, stopping asks to sign in and changes nothing" do
    post admin_student_booking_stop_path(lisa), params: { reason: "Card disputes" }
    assert_redirected_to admin_sign_in_path
    assert_not BookingStop.stopped?(lisa)
  end

  test "staff stop Lisa booking with a reason, the pages show it, and lifting lets her book again" do
    sam = sign_in_staff
    get admin_student_path(lisa)
    assert_includes page, "Why can't they book?"

    travel_to(t("2026-12-12 10:00")) { post admin_student_booking_stop_path(lisa), params: { reason: "Two card disputes; waiting to hear back" } }
    assert_redirected_to admin_student_path(lisa, anchor: "booking")
    assert_equal "Lisa Moh can't book now.", flash[:notice]
    stop = BookingStop.standing.sole
    assert_equal [ lisa, sam, "Two card disputes; waiting to hear back", t("2026-12-12 10:00") ],
                 [ stop.user, stop.stopped_by, stop.reason, stop.stopped_at ]
    assert_empty Notification.where(user: lisa)

    get admin_student_path(lisa)
    assert_includes page, "Booking stopped"
    assert_includes page, "Two card disputes; waiting to hear back"
    assert_includes page, "Let them book again"
    get admin_students_path
    assert_includes page, "Booking stopped"

    post admin_student_booking_stop_path(lisa), params: { reason: "Again" }
    assert_equal "Lisa Moh is already stopped from booking.", flash[:alert]

    travel_to(t("2026-12-13 09:00")) { delete admin_student_booking_stop_path(lisa) }
    assert_equal "Lisa Moh can book again.", flash[:notice]
    assert_not BookingStop.stopped?(lisa)
    assert_equal [ sam, t("2026-12-13 09:00") ], [ stop.reload.lifted_by, stop.lifted_at ]

    get admin_student_path(lisa)
    assert_includes page, "lifted by Sam Staff"
    assert_includes page, "Why can't they book?"

    delete admin_student_booking_stop_path(lisa)
    assert_equal "Lisa Moh isn't stopped from booking.", flash[:alert]
  end

  test "somebody switched off can't move or cancel, so the page doesn't say they can; a stop outlasts it" do
    sign_in_staff
    keeps = "They can still move or cancel them."
    get admin_student_path(lisa)
    assert_includes page, keeps

    lisa.update!(switched_off_at: Time.current)
    get admin_student_path(lisa)
    assert_not_includes page, keeps
    assert_select "#booking .admin-hint", /The account is switched off, so Lisa Moh can't sign in, book, move or cancel anything/
    post admin_student_booking_stop_path(lisa), params: { reason: "Card disputes" }
    delete admin_student_booking_stop_path(lisa)
    assert_equal "The stop is lifted. Lisa Moh still can't book: the account is switched off.", flash[:notice]

    post admin_student_booking_stop_path(lisa), params: { reason: "Card disputes" }
    lisa.update!(switched_off_at: nil)
    assert BookingStop.stopped?(lisa)
    lisa.update!(closed_at: Time.current)
    delete admin_student_booking_stop_path(lisa)
    assert_equal "The stop is lifted. Lisa Moh still can't book: the account is closed.", flash[:notice]
  end

  test "a stop needs a reason, and only a student can be stopped" do
    sign_in_staff
    post admin_student_booking_stop_path(lisa), params: { reason: "  " }
    assert_equal "Write why Lisa Moh can't book.", flash[:alert]
    assert_not BookingStop.exists?

    post admin_student_booking_stop_path(users(:daniel)), params: { reason: "No" }
    assert_response :not_found
  end

  test "a stop is on one login: another parent of the same child can still book them" do
    GuardianLink.create!(parent: lisa, learner: learners(:chloe))
    GuardianLink.create!(parent: users(:marcus), learner: learners(:chloe))
    BookingStop.create!(user: lisa, stopped_by: users(:daniel), reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    book = ->(who) { Requests::Book.new(who, coach_profiles(:daniel), times: [ t("2026-12-13 09:00") ], now: t("2026-12-12 08:45"),
                                        learner_id: learners(:chloe).id).call }

    assert_equal "account_stopped", assert_raises(Requests::Refused) { book.(lisa) }.code
    lesson = book.(users(:marcus)).lessons.sole
    assert_equal [ users(:marcus), learners(:chloe) ], [ lesson.payer, lesson.learner ]
  end
end
