require "test_helper"

# Drafts that are right alone and need a line of each other's once they are in together (the landing rehearsal).
class LandingTogetherTest < ActiveSupport::TestCase
  setup do
    @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: %w[admin])
    @lisa = users(:lisa)
  end

  # P49 and S107 each have an email that a closed account's address still gets
  test "each of the two emails to a closed account's address leaves, and no other" do
    @lisa.update_columns(closed_at: Time.current)
    sent = ->(mail) { ActionMailer::Base.deliveries.size.then { |n| mail.deliver_now; ActionMailer::Base.deliveries.size - n } }
    assert_equal [ 1, 1 ], [ ClosedMailer.closed(@lisa), OldAccountMailer.moved(@lisa.email, "Lisa") ].map(&sent)
    assert_equal 0, sent.(CodeMailer.password_changed(@lisa))
  end

  # M239, second part, with Q85
  test "a week the payer was never asked to accept, cancelled late in a stop, isn't charged to a card saved after it" do
    sarah = users(:sarah_koh)
    sarah.update!(airwallex_customer_id: "cus_1")
    with_payments do
      travel_to t("2026-12-14 09:00")
      pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
      series = RecurringSeries.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:sarah_koh), payer: sarah, status: "active",
                                       weekday: 2, start_minute: 1200, duration_minutes: 60, starts_on: Date.new(2026, 12, 15), rate_cents: 8000,
                                       coach_confirmed_at: t("2026-12-11 09:00"))
      week = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 20:00"), ends_at: t("2026-12-15 21:00"), recurring_series: series,
                              series_usual_starts_at: t("2026-12-15 20:00"))
      travel_to t("2026-12-15 12:00")
      Lessons::CancelByStudent.new(sarah, week, scope: "this_lesson", now: Time.current).call
      travel 5.minutes
      give_card(sarah)
      travel_to t("2026-12-15 16:00")
      pause.update!(ended_at: Time.current)
      2.times { CardChargesJob.perform_now }
      assert_empty CardPayment.where(lesson: week, status: "charged")
      assert_empty UnpaidCharge.where(lesson: week)
    end
  end

  test "a card page doesn't say that nothing is taken while a lesson cancelled late in the stop is still to charge" do
    sarah = users(:sarah_koh)
    sarah.update!(airwallex_customer_id: "cus_1")
    with_payments do
      travel_to t("2026-12-14 09:00")
      pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: Time.current)
      late = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 20:00"), ends_at: t("2026-12-15 21:00"))
      said = -> { Student::CardPage.new(sarah, now: Time.current).facts_line }
      travel_to t("2026-12-15 12:00")
      Lessons::CancelByStudent.new(sarah, late, scope: "this_lesson", now: Time.current).call
      pause.update!(ended_at: Time.current)
      assert_not_includes said.call, "Nothing is taken"
      CardChargesJob.perform_now
      UnpaidCharge.sole.update!(paid_at: Time.current, paid_to: "coach")
      assert_includes said.call, "Nothing is taken when you add a card."
    end
  end

  # M235 with D79.
  def given_back(lesson) = OldAppRefund.create!(lesson: lesson, amount_cents: 8000, given_back_at: Time.current, given_back_by: @sam)

  test "a holiday goes: a lesson stays cancelled with the mark, and with one that was undone" do
    travel_to t("2026-12-12 08:45")
    lessons = %i[chloe_dec_19 chloe_jan_2].map { lessons(_1) }.each { |lesson| lesson.update!(paid_in_old_app: true) }
    CoachHoliday.where(coach_profile: coach_profiles(:daniel)).destroy_all
    Holidays::Set.new(coach_profiles(:daniel), starts_on: Date.new(2026, 12, 18), ends_on: Date.new(2027, 1, 3), now: Time.current).call
    given_back(lessons.first)
    given_back(lessons.last).update!(undone_at: Time.current, undone_by: @sam)
    Holidays::Change.new(CoachHoliday.find_by!(starts_on: "2026-12-18"), now: Time.current).call
    assert_equal %w[cancelled cancelled], lessons.map { _1.reload.status }
    assert_equal [ lessons.last ], Lesson.old_app_to_give_back.to_a
  end

  test "deciding that the coach was there after all: staff read first that the money was given back, and it stays their decision" do
    travel_to t("2026-12-12 08:45")
    lesson = create_confirmed(learner: :chloe, payer: @lisa, paid_in_old_app: true, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    NoShows::Report.new(@lisa, lesson, now: t("2026-12-10 10:20")).call
    NoShows::Answer.new(lesson, agree: true, now: t("2026-12-10 10:30"), by: users(:daniel)).call
    choice = -> { Disagreements::ChargeAfterAll.for(Lesson.find(lesson.id), now: Time.current) }
    assert_includes choice.call.note, "Check in Stripe first whether it went back"
    given_back(lesson)
    assert_equal "It went ahead after all: nobody pays for it, S$80 was given back", choice.call.label
    assert_equal "What the old app took for this lesson, S$80, was given back in Stripe on Sat 12 Dec. " \
                 "If it went ahead after all, nobody pays for it.", choice.call.note
    choice.call.call
    line = -> { Admin::LessonMoney.new(Lesson.find(lesson.id)).lines.find { _1.label == "Given back by hand, in Stripe" }.value }
    assert_equal [ "confirmed", "S$80: then the lesson was put on again, and nobody pays for it" ], [ lesson.reload.status, line.call ]
  end
end
