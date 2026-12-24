require "test_helper"

module Lessons
  # A lesson the old app took the money for, cancelled here (M235): who stands under "To give back by hand", and what the
  # student reads. Every lesson is Lisa's, S$80, with Daniel; a Friday four days ahead unless it says otherwise.
  class OldAppMoneyBackTest < ActiveSupport::TestCase
    NOW = "2026-12-14 08:00".freeze
    LINE = "It was paid for in the old app, so HiCoach gives the money back.".freeze

    setup { travel_to t(NOW) }

    def lisa = users(:lisa)
    def daniel = coach_profiles(:daniel)

    def lesson(starts = "2026-12-18 10:00", **attributes)
      create_confirmed(learner: :chloe, payer: lisa, paid_in_old_app: true, starts_at: t(starts), ends_at: t(starts) + 1.hour, **attributes)
    end

    def listed?(lesson) = Lesson.old_app_to_give_back.exists?(lesson.id)
    def page(lesson, user = lisa) = Student::LessonPage.new(Lesson.find(lesson.id), user, now: Time.current).intro
    def coach_cancels(lesson, reason: "other") = CancelByCoach.new(daniel, lesson, reason: reason, scope: "this_lesson", now: Time.current).call
    def lisa_cancels(lesson) = CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: Time.current).call
    def before(lesson, user = lisa) = Student::CancelPage.new(lesson, scope: "this_lesson", now: Time.current, user: user).intro_lines.first

    # On the list, and nobody reads that nothing is charged.
    def assert_goes_back(lesson)
      assert listed?(lesson)
      assert_includes page(lesson), LINE
      assert_equal 1, page(lesson).scan("old app").size
      assert_not_includes page(lesson), "Nothing is charged"
      assert_includes Admin::LessonMoney.new(lesson.reload).lines.map(&:label), "To give back by hand, in Stripe"
      assert_empty lesson.card_payments
      assert_empty CreditBatch.where(lesson: lesson)
    end

    test "the coach cancels: it stands on the list, and the page and the notice say that the money goes back" do
      booked = lesson
      assert_not listed?(booked)
      coach_cancels(booked)
      assert_goes_back booked
      notice = Notification.find_by!(user: lisa, lesson: booked, kind: "lesson_cancelled_by_coach")
      assert_equal "Daniel cancelled Chloe's lesson on Fri 18 Dec, 10:00 am. #{LINE}", Push::Words.for(notice).body
    end

    test "the student cancels in time: she reads it before and after, and so does the other parent" do
      booked = lesson
      tom = User.create!(name: "Tom Tan", email: "tom.tan@example.sg", roles: [ "student" ])
      GuardianLink.create!(parent: tom, learner: booked.learner)
      assert_equal LINE, before(booked)
      assert_equal LINE, before(booked, tom)
      lisa_cancels(booked)
      assert_goes_back booked
      assert_includes page(booked, tom), LINE
    end

    test "the coach's holiday: the notice about several lessons names the one whose money goes back" do
      booked = lesson("2026-12-18 07:00")
      day = Date.new(2026, 12, 18)
      Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
      assert_goes_back booked
      words = Push::Words.for(Notification.find_by!(user: lisa, kind: "coach_holiday")).body
      assert_includes words, "Chloe's lesson on Fri 18 Dec was paid for in the old app, so HiCoach gives the money back."
    end

    test "an account that is switched off, and a request the coach declines" do
      asked = lesson("2026-12-18 12:00", status: "waiting_for_coach")
      Requests::DeclineBooking.new(daniel, asked, now: Time.current).call
      assert_goes_back asked

      booked = lesson
      Admin::AccountSwitches.off(daniel.user, by: users(:marcus), reason: "Test", now: Time.current)
      assert_goes_back booked
      notice = Notification.find_by!(user: lisa, lesson: booked, kind: "lesson_cancelled_account_off")
      assert_includes notice.body, LINE
    end

    test "a switched-off coach's weekly lessons: the one notice names each week whose money goes back" do
      series = RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:chloe), payer: lisa, weekday: 5,
                                       start_minute: 10 * 60, duration_minutes: 60, starts_on: Date.new(2026, 12, 18), status: "active", rate_cents: 8000)
      weeks = %w[2026-12-18 2026-12-25 2027-01-01].map { |day| lesson("#{day} 10:00", recurring_series: series, series_usual_starts_at: t("#{day} 10:00"), paid_in_old_app: day != "2027-01-01") }
      Admin::AccountSwitches.off(daniel.user, by: users(:marcus), reason: "Test", now: Time.current)
      assert_equal [ true, true, false ], weeks.map { listed?(_1) }
      body = Notification.find_by!(user: lisa, recurring_series: series, kind: "lesson_cancelled_account_off").body
      assert_includes body, "The lesson on Fri 18 Dec was paid for in the old app, so HiCoach gives the money back. " \
                            "The lesson on Fri 25 Dec was paid for in the old app, so HiCoach gives the money back."
      assert_not_includes body, "1 Jan"
      assert_not_includes body, "Nothing is charged"
    end

    test "whatever the reason, exactly the cancellations that aren't charged are on the list" do
      booked = lesson
      booked.update!(status: "cancelled")
      Cancellation::REASONS.product([ true, false ]).each do |reason, late|
        Cancellation.where(lesson: booked).delete_all
        cancellation = Cancellation.create!(lesson: Lesson.find(booked.id), reason: reason, inside_window: late)
        assert_equal !cancellation.charged?, listed?(booked), "#{reason}, #{late ? 'late' : 'in time'}"
      end
    end

    test "late, nothing goes back, and the student reads so before she cancels" do
      soon = lesson("2026-12-14 12:00")
      assert_equal "It's less than 24 hours before the lesson, so what you paid for it in the old app doesn't come back.", before(soon)
      lisa_cancels(soon)
      assert soon.reload.cancellation.charged?
      assert_not listed?(soon)
      assert_not_includes page(soon), LINE
    end

    test "rain keeps its own rule: the hour comes back as credit, and nothing by hand" do
      soon = lesson("2026-12-14 09:30")
      coach_cancels(soon, reason: "weather")
      assert_not listed?(soon)
      assert_equal 60, CreditBatch.where(lesson: soon).sum(:minutes)
      assert_not_includes page(soon), LINE
    end

    test "not one the old app wasn't paid for, nor one it can't tell or that credit paid for" do
      [ false, nil ].each_with_index do |paid, index|
        other = lesson("2026-12-18 #{10 + (index * 2)}:00", paid_in_old_app: paid)
        coach_cancels(other)
        assert_not listed?(other)
        assert_includes page(other), "Nothing is charged."
      end
    end

    test "not one the old app cancelled itself, and one put back leaves the list" do
      booked = lesson
      coach_cancels(booked)
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: booked.id, created_at: 1.day.ago)
      assert listed?(booked), "moved first, cancelled here"
      V1Import.where(v2_id: booked.id).update_all(created_at: 1.day.from_now)
      assert_not listed?(booked)

      V1Import.where(v2_id: booked.id).delete_all
      booked.cancellation.destroy!
      booked.update!(status: "confirmed")
      assert_not listed?(booked)
    end
  end
end
