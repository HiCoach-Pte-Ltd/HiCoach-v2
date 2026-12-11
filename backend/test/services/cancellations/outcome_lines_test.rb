require "test_helper"

module Cancellations
  class OutcomeLinesTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am; Priya's lesson is Sun 13 Dec 8:00 am (23 h 15 min away), S$80 on card.
    def now
      t("2026-12-12 08:45")
    end

    def connected?(user)
      CalendarConnection.exists?(user: user)
    end

    def outcome_lines(fixture, kind)
      lesson = lessons(fixture)
      Cancellations::OutcomeLines.for(lesson: lesson,
                                      decision: Cancellations::Rules.decide(lesson: lesson, kind: kind, now: now),
                                      payment: Lessons::Payment.new(lesson, now: now),
                                      coach_connected: connected?(lesson.coach_profile.user),
                                      student_connected: connected?(lesson.payer))
    end

    test "the cancel sheet's lines for Priya, Other" do
      assert_equal [ "Priya isn't charged. The S$80 hold on the card is released.",
                     "You get 1 penalty point, because the lesson is less than 24 hours away.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome_lines(:priya_next_sunday, "coach_other")
    end

    test "a lesson link nobody has claimed names the student, starting the sentence with a capital" do
      lesson = lessons(:priya_next_sunday)
      lesson.update_columns(payer_id: nil)
      lesson.learner.update_columns(name: "New student")
      assert_equal "The student isn't charged. The S$80 hold on the card is released.", outcome_lines(:priya_next_sunday, "coach_other").first
    end

    test "no calendar line when neither has connected one" do
      CalendarConnection.delete_all
      assert_equal 2, outcome_lines(:priya_next_sunday, "coach_other").size
    end

    test "only the student's calendar is named when only the student has connected one" do
      CalendarConnection.where(user: users(:daniel)).delete_all
      assert_equal "The lesson leaves Priya's Google Calendar.", outcome_lines(:priya_next_sunday, "coach_other").last
    end

    test "Weather, Priya on Sun 13 Dec 8:00 am" do
      assert_equal [ "Priya is charged S$80 and gets 1 h of credit to book with you again.",
                     "No penalty point: weather cancellations don't count.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome_lines(:priya_next_sunday, "coach_weather")
    end

    test "The student asked, before the window" do
      assert_equal [ "Sarah isn't charged. The S$80 hold on the card is released.",
                     "The lesson leaves your Google Calendar and Sarah's." ], outcome_lines(:sarah_chen_dec_17, "coach_student_asked")
    end

    test "The student asked, inside the window" do
      assert_equal [ "Priya is charged S$80: the lesson is inside your 24-hour cancellation window. You can waive some or all of it afterwards.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome_lines(:priya_next_sunday, "coach_student_asked")
    end

    test "a lesson paid with credits, Other" do
      lessons(:priya_next_sunday).update!(reserved_credit_minutes: 60)
      assert_equal [ "Priya isn't charged. 1 h of credit goes back to Priya's credits.",
                     "You get 1 penalty point, because the lesson is less than 24 hours away.",
                     "The lesson leaves your Google Calendar and Priya's." ], outcome_lines(:priya_next_sunday, "coach_other")
    end

    test "Lisa pays for Chloe with credits" do
      assert_equal "Lisa isn't charged. 1 h of credit goes back to Lisa's credits.", outcome_lines(:chloe_dec_19, "coach_other").first
    end

    test "a card lesson whose hold is not placed yet: nothing is taken from the card" do
      assert_equal [ "Sarah isn't charged. Nothing is taken from the card.",
                     "The lesson leaves your Google Calendar and Sarah's." ], outcome_lines(:sarah_chen_dec_31, "coach_other")
    end

    test "weather more than 24 hours away has no penalty line" do
      assert_equal [ "Sarah is charged S$80 and gets 1 h of credit to book with you again.",
                     "The lesson leaves your Google Calendar and Sarah's." ], outcome_lines(:sarah_chen_dec_17, "coach_weather")
    end

    def lines_for(lesson, kind)
      Cancellations::OutcomeLines.for(lesson: lesson, decision: Cancellations::Rules.decide(lesson: lesson, kind: kind, now: now),
                                      payment: Lessons::Payment.new(lesson, now: now), coach_connected: false, student_connected: false)
    end

    # Priya, Sun 13 Dec 12:00 - 1:30 pm: 1 credit reserved, S$40 on the card.
    def part_credit_lesson
      create_confirmed(learner: :priya, starts_at: t("2026-12-13 12:00"), ends_at: t("2026-12-13 13:30"), reserved_credit_minutes: 60)
    end

    test "weather on a lesson paid with credits: the credit is used, one name for one thing" do
      assert_equal "Lisa's 1 h of credit for the lesson is used, and Lisa gets 1 h of credit to book with you again.",
                   outcome_lines(:chloe_dec_19, "coach_weather").first
    end

    test "the student asked, on a lesson paid with credits" do
      assert_equal "Lisa isn't charged. 1 h of credit goes back to Lisa's credits.", outcome_lines(:chloe_dec_19, "coach_student_asked").first
      assert_equal "Lisa's 1 h of credit for the lesson is used: the lesson is inside your 24-hour cancellation window. " \
                   "You can waive some or all of it afterwards.",
                   lines_for(lessons(:chloe_today), "coach_student_asked").first
    end

    test "weather on a lesson paid part with credit, part by card" do
      assert_equal "Priya's 1 h of credit for the lesson is used and the card is charged S$40. Priya gets 1 h 30 min of credit to book with you again.",
                   lines_for(part_credit_lesson, "coach_weather").first
    end

    test "the student asked, part credit and part card, before and inside the window" do
      l = part_credit_lesson
      assert_equal "Priya isn't charged. The S$40 hold on the card is released. 1 h of credit goes back to Priya's credits.",
                   lines_for(l, "coach_student_asked").first
      l.update!(starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:30"))
      assert_equal "Priya's 1 h of credit for the lesson is used and the card is charged S$40: the lesson is inside your 24-hour " \
                   "cancellation window. You can waive some or all of it afterwards.", lines_for(l, "coach_student_asked").first
    end

    # Priya, Sun 13 Dec 12:00 - 1:00 pm, at a rate of S$0: nothing comes off the card or credits.
    def free_lesson(starts_at: t("2026-12-13 12:00"))
      create_confirmed(learner: :priya, starts_at: starts_at, ends_at: starts_at + 1.hour, rate_cents: 0)
    end

    test "a free lesson, weather: not charged and no credit comes back" do
      assert_equal [ "Priya isn't charged." ], lines_for(free_lesson, "coach_weather")
      assert_equal [ "Priya isn't charged.", "No penalty point: weather cancellations don't count." ],
                   lines_for(free_lesson(starts_at: t("2026-12-12 18:00")), "coach_weather")
    end

    test "a free lesson, the student asked, before or inside the window: not charged, nothing to waive" do
      assert_equal [ "Priya isn't charged." ], lines_for(free_lesson, "coach_student_asked")
      assert_equal [ "Priya isn't charged." ], lines_for(free_lesson(starts_at: t("2026-12-12 18:00")), "coach_student_asked")
    end

    test "a charge of S$0 for a reason the cancel sheet doesn't offer: just not charged" do
      l = free_lesson
      decision = Cancellations::Rules::Decision.new(reason: "student_holiday", inside_window: true, within_24_hours: false, charged: true,
                                                    reserved_credits_returned: false, credit_back_minutes: 0, penalty_reason: nil)
      assert_equal [ "Priya isn't charged." ], Cancellations::OutcomeLines.for(lesson: l, decision: decision, payment: Lessons::Payment.new(l, now: now),
                                                                               coach_connected: false, student_connected: false)
    end

    # Marcus, Sun 13 Dec 12:00 - 1:30 pm, paid fully with 1 h 30 min of credit.
    def ninety_minutes_of_credits
      create_confirmed(learner: :marcus, starts_at: t("2026-12-13 12:00"), ends_at: t("2026-12-13 13:30"), reserved_credit_minutes: 90)
    end

    test "more than an hour of credit keeps a singular verb: weather" do
      assert_equal "Marcus's 1 h 30 min of credit for the lesson is used, and Marcus gets 1 h 30 min of credit to book with you again.",
                   lines_for(ninety_minutes_of_credits, "coach_weather").first
    end

    test "more than an hour of credit keeps a singular verb: Other" do
      assert_equal [ "Marcus isn't charged. 1 h 30 min of credit goes back to Marcus's credits." ], lines_for(ninety_minutes_of_credits, "coach_other")
    end

    test "credits and card together" do
      l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:30"), reserved_credit_minutes: 60)
      lines = Cancellations::OutcomeLines.for(lesson: l, decision: Cancellations::Rules.decide(lesson: l, kind: "coach_other", now: now),
                                              payment: Lessons::Payment.new(l, now: now), coach_connected: false, student_connected: false)
      assert_equal [ "Marcus isn't charged. The S$40 hold on the card is released. 1 h of credit goes back to Marcus's credits.",
                     "You get 1 penalty point, because the lesson is less than 24 hours away." ], lines
    end
  end
end
