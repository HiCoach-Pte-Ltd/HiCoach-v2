require "test_helper"

module Coach
  class CancellationPreviewTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am. Priya: Sun 13 Dec 8:00 am, S$80 on card (held). Chloe's Saturdays: Lisa's
    # credits, Sat 12 Dec 11:00 am (less than 24 hours away), 19 Dec and 2 Jan (26 Dec is Daniel's holiday).
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def preview(fixture, reason, scope: "this_lesson", now: self.now)
      lesson = fixture.is_a?(Symbol) ? lessons(fixture) : fixture
      CancellationPreview.new(coach, lesson, reason: reason, scope: scope, now: now).call
    end

    def outcome(...) = preview(...)[:outcome]

    test "the Cancel-reason-sheet board: Priya, Other" do
      assert_equal({ reason: "other", scope: "this_lesson", lessons_count: 1,
                     outcome: [ "Priya isn't charged. The S$80 hold on the card is released.",
                                "You get 1 penalty point, because the lesson is less than 24 hours away.",
                                "The lesson leaves your Google Calendar and Priya's." ] }, preview(:priya_next_sunday, "other"))
    end

    test "Weather and The student asked, for Priya" do
      assert_equal [ "Priya is charged S$80 and gets 1 h of credit to book with you again.",
                     "No penalty point: weather cancellations don't count.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome(:priya_next_sunday, "weather")
      assert_equal [ "Priya is charged S$80: the lesson is inside your 24-hour cancellation window. You can waive some or all of it afterwards.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome(:priya_next_sunday, "student_asked")
    end

    test "a card lesson not held yet, Other" do
      assert_equal [ "Sarah isn't charged. Nothing is taken from the card.", "The lesson leaves your Google Calendar and Sarah's." ],
                   outcome(:sarah_chen_dec_31, "other")
    end

    test "part credit and part card, cancelled free" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"), reserved_credit_minutes: 60)
      assert_equal [ "Marcus isn't charged. The S$40 hold on the card is released. 1 h of credit goes back to Marcus's credits.",
                     "The lesson leaves your Google Calendar." ], outcome(l, "other")
    end

    test "a S$0 lesson cancelled for weather is not charged and still gets the length back (open question 2)" do
      lessons(:priya_next_sunday).update!(rate_cents: 0)
      assert_equal "Priya isn't charged and gets 1 h of credit to book with you again.", outcome(:priya_next_sunday, "weather").first
    end

    test "all later on Chloe's series, Other: the lines are summed" do
      p = preview(:chloe_today, "other", scope: "all_later")
      assert_equal [ "all_later", 3 ], p.values_at(:scope, :lessons_count)
      assert_equal [ "3 lessons are cancelled. Lisa isn't charged; 3 h of credit goes back to Lisa's package.",
                     "You get 1 penalty point, for the lesson less than 24 hours away.",
                     "The lessons leave your Google Calendar and Lisa's." ], p[:outcome]
    end

    test "all later, with two lessons less than 24 hours away" do
      lessons(:chloe_dec_19).move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
      assert_equal "You get 2 penalty points, for the 2 lessons less than 24 hours away.", outcome(:chloe_today, "other", scope: "all_later")[1]
    end

    test "all later with nothing less than 24 hours away has no penalty line" do
      assert_equal [ "2 lessons are cancelled. Lisa isn't charged; 2 h of credit goes back to Lisa's package.",
                     "The lessons leave your Google Calendar and Lisa's." ], outcome(:chloe_dec_19, "other", scope: "all_later")
    end

    test "all later for weather on Chloe's series" do
      assert_equal [ "3 lessons are cancelled. Lisa's 3 h of credit for the lessons is used, and Lisa gets 3 h of credit to book with you again.",
                     "No penalty point: weather cancellations don't count.",
                     "The lessons leave your Google Calendar and Lisa's." ], outcome(:chloe_today, "weather", scope: "all_later")
    end

    test "all later on a card series: one hold released, the later lessons not held yet" do
      CalendarConnection.where(user: users(:daniel)).delete_all
      assert_equal [ "2 lessons are cancelled. Sarah isn't charged; the S$80 hold on the card is released.",
                     "The lessons leave Sarah's Google Calendar." ], outcome(:sarah_chen_dec_17, "other", scope: "all_later")
      assert_equal [ "1 lesson is cancelled. Sarah isn't charged; nothing is taken from the card.",
                     "The lesson leaves Sarah's Google Calendar." ], outcome(:sarah_chen_dec_31, "other", scope: "all_later")
    end

    test "all later, the student asked: lessons before the window come back as credit, the one inside it can be waived" do
      assert_equal [ "3 lessons are cancelled. Lisa's 3 h of credit for the lessons is used, and Lisa gets 2 of the lessons back as 2 h of credit with you. " \
                     "The Sat 12 Dec lesson is inside your 24-hour cancellation window. You can waive some or all of that lesson afterwards.",
                     "The lessons leave your Google Calendar and Lisa's." ], outcome(:chloe_today, "student_asked", scope: "all_later")
      assert_equal "2 lessons are cancelled. Lisa's 2 h of credit for the lessons is used, and Lisa gets the lessons back as 2 h of credit with you.",
                   outcome(:chloe_dec_19, "student_asked", scope: "all_later").first
    end

    test "all later, the student asked, a card series: the inside lesson is named by its Singapore date" do
      l = lessons(:sarah_chen_dec_17)
      l.update!(starts_at: t("2026-12-18 00:30"), ends_at: t("2026-12-18 01:30"))
      assert_equal "2 lessons are cancelled. Sarah is charged S$160 and gets 1 of the lessons back as 1 h of credit with you. " \
                   "The Fri 18 Dec lesson is inside your 24-hour cancellation window. You can waive some or all of that lesson afterwards.",
                   outcome(l, "student_asked", scope: "all_later", now: t("2026-12-17 08:00")).first
    end

    test "refusals: a lesson that can't be cancelled, an unknown reason or scope" do
      assert_equal "not_cancellable", assert_raises(::Requests::Refused) { preview(:marcus_today, "other", now: t("2026-12-12 09:00")) }.code
      assert_equal "invalid_reason", assert_raises(::Requests::Refused) { preview(:priya_next_sunday, "rain") }.code
      assert_equal "invalid_scope", assert_raises(::Requests::Refused) { preview(:priya_next_sunday, "other", scope: "all_later") }.code
    end

    test "a preview changes nothing" do
      assert_no_difference([ "Cancellation.count", "PenaltyPoint.count", "Notification.count" ]) { preview(:chloe_today, "other", scope: "all_later") }
      assert_equal "confirmed", lessons(:chloe_today).reload.status
    end

    test "withdrawing a lesson link waiting for the student releases no hold: none was placed" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 09:00"), status: "waiting_for_student")
      assert_equal "Marcus isn't charged. Nothing is taken from the card.", outcome(link, "other").first
    end
  end
end
