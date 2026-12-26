require "test_helper"

module Coach
  class CancellationPreviewTest < ActiveSupport::TestCase
    CHLOE_STOPS = "Chloe's weekly lesson on Saturdays at 11:00 am stops, and you can give the time to someone else."
    SARAH_STOPS = "Sarah's weekly lesson on Thursdays at 6:00 pm stops, and you can give the time to someone else."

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
      assert_equal({ reason: "other", scope: "this_lesson", starts_at: "2026-12-13T08:00:00+08:00", lessons_count: 1, note_needed: false,
                     outcome: [ "Priya isn't charged. The S$80 hold on the card is released.",
                                "You get 1 penalty point, because the lesson is less than 24 hours away.",
                                "The lesson leaves your Google Calendar and Priya's." ],
                     shown: "#{t("2026-12-13 08:00").to_i}-1-0-0-0-0-1-0-0" }, preview(:priya_next_sunday, "other"))
    end

    test "Weather and The student asked, for Priya" do
      assert_equal [ "Priya is charged S$80 and gets 1 h of credit for this weather cancellation.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome(:priya_next_sunday, "weather", now: t("2026-12-13 06:00"))
      assert_not preview(:priya_next_sunday, "student_asked")[:note_needed]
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

    test "a free lesson cancelled for weather is not charged and gets no credit back" do
      lessons(:priya_next_sunday).update!(rate_cents: 0)
      assert_equal "Priya isn't charged.", outcome(:priya_next_sunday, "weather", now: t("2026-12-13 06:00")).first
    end

    test "the student asked before the window: cancelled free" do
      assert_equal [ "Sarah isn't charged. The S$80 hold on the card is released.", "The lesson leaves your Google Calendar and Sarah's." ],
                   outcome(:sarah_chen_dec_17, "student_asked")
    end

    test "weather before 2 hours ahead, or for all later lessons, is refused with the sentence that says why" do
      early = assert_raises(::Requests::Refused) { preview(:priya_next_sunday, "weather") }
      assert_equal [ "invalid_reason", "A lesson can be cancelled for weather from 2 hours before it starts." ], [ early.code, early.message ]
      series = assert_raises(::Requests::Refused) { preview(:chloe_today, "weather", scope: "all_later", now: t("2026-12-12 10:00")) }
      assert_equal [ "invalid_reason", "Weather cancels one lesson, not all future lessons. Pick another reason, or cancel this lesson only." ],
                   [ series.code, series.message ]
    end

    test "all later on Chloe's series, Other: the lines are summed" do
      p = preview(:chloe_today, "other", scope: "all_later")
      assert_equal [ "all_later", 3 ], p.values_at(:scope, :lessons_count)
      assert_equal [ CHLOE_STOPS,
                     "3 lessons are cancelled. Lisa isn't charged; 3 h of credit goes back to Lisa's credits.",
                     "You get 1 penalty point, for the lesson less than 24 hours away.",
                     "The lessons leave your Google Calendar and Lisa's." ], p[:outcome]
    end

    test "all later, a weekly lesson moved for good: the day and time that stop are the new ones" do
      SeriesPeriod.create!(recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 12), offset_minutes: 28 * 60)
      lessons(:chloe_today).move_to!(t("2026-12-13 15:00"), t("2026-12-13 16:00"))
      assert_equal "Chloe's weekly lesson on Sundays at 3:00 pm stops, and you can give the time to someone else.",
                   outcome(:chloe_today, "other", scope: "all_later").first
    end

    test "all later, with two lessons less than 24 hours away" do
      lessons(:chloe_dec_19).move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
      assert_equal "You get 2 penalty points, for the 2 lessons less than 24 hours away.", outcome(:chloe_today, "other", scope: "all_later")[2]
    end

    test "all later with nothing less than 24 hours away has no penalty line" do
      assert_equal [ CHLOE_STOPS,
                     "2 lessons are cancelled. Lisa isn't charged; 2 h of credit goes back to Lisa's credits.",
                     "The lessons leave your Google Calendar and Lisa's." ], outcome(:chloe_dec_19, "other", scope: "all_later")
    end

    test "all later on a card series: one hold released, the later lessons not held yet" do
      CalendarConnection.where(user: users(:daniel)).delete_all
      assert_equal [ SARAH_STOPS,
                     "2 lessons are cancelled. Sarah isn't charged; the S$80 hold on the card is released.",
                     "The lessons leave Sarah's Google Calendar." ], outcome(:sarah_chen_dec_17, "other", scope: "all_later")
      assert_equal [ SARAH_STOPS,
                     "1 lesson is cancelled. Sarah isn't charged; nothing is taken from the card.",
                     "The lesson leaves Sarah's Google Calendar." ], outcome(:sarah_chen_dec_31, "other", scope: "all_later")
    end

    test "all later, the student asked: the lesson inside the window is charged and can be waived, the ones before it are free" do
      assert_equal [ CHLOE_STOPS,
                     "3 lessons are cancelled. Lisa's 1 h of credit for the lesson is used: the Sat 12 Dec lesson is inside your 24-hour " \
                     "cancellation window. You can waive some or all of that lesson afterwards. The other 2 lessons aren't charged; " \
                     "2 h of credit goes back to Lisa's credits.",
                     "The lessons leave your Google Calendar and Lisa's." ], outcome(:chloe_today, "student_asked", scope: "all_later")
      assert_equal "2 lessons are cancelled. Lisa isn't charged; 2 h of credit goes back to Lisa's credits.",
                   outcome(:chloe_dec_19, "student_asked", scope: "all_later").second
    end

    test "all later, the student asked, a card series: the inside lesson is named by its Singapore date" do
      l = lessons(:sarah_chen_dec_17)
      l.update!(starts_at: t("2026-12-18 00:30"), ends_at: t("2026-12-18 01:30"))
      assert_equal "2 lessons are cancelled. Sarah is charged S$80: the Fri 18 Dec lesson is inside your 24-hour cancellation window. " \
                   "You can waive some or all of that lesson afterwards. The other lesson isn't charged; nothing is taken from the card.",
                   outcome(l, "student_asked", scope: "all_later", now: t("2026-12-17 08:00")).second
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

    test "withdrawing a lesson link the student hasn't accepted: no reason, no hold to release, no penalty point" do
      link = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:00"), status: "waiting_for_student")
      assert_equal({ reason: nil, scope: "this_lesson", starts_at: "2026-12-12T18:00:00+08:00", lessons_count: 1, note_needed: false,
                     outcome: [ "Marcus isn't charged. Nothing is taken from the card." ],
                     shown: "#{t("2026-12-12 18:00").to_i}-1-0-0-0-0-0-0-0" },
                   preview(link, nil), "no calendar line: an unconfirmed lesson was never in one")
    end
  end
end
