require "test_helper"

# What a cancelled lesson's page, in the app too, says about why (Student::LessonPage#intro).
class StudentLessonPageTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def now = t("2026-12-12 08:45")
  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def dec_19 = lessons(:chloe_dec_19)

  def intro(lesson, user = lesson.payer, at: now)
    Student::LessonPage.new(Student::LessonPage.find(user, lesson.id), user, now: at).intro
  end

  def lesson(starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  test "every reason a lesson is cancelled for has a sentence" do
    Cancellation::REASONS.each do |reason|
      booked = lesson
      Cancellation.create!(lesson: booked, reason: reason, inside_window: false, cancelled_at: now)
      booked.update!(status: "cancelled")
      assert intro(booked).present?, reason
    end
  end

  test "a payment that couldn't be held says why, as the email did" do
    unsaved = lesson(starts_at: t("2026-12-17 10:00"))
    Payments::HoldFailed.new(unsaved, now: now).call
    give_card(unsaved.payer)
    assert_equal "You had no card saved, so this lesson was cancelled on Sat 12 Dec. Nothing is charged.", intro(unsaved)

    booked = lesson
    Payments::HoldFailed.new(booked, now: now).call
    assert_equal "We couldn't hold the payment, so this lesson was cancelled on Sat 12 Dec. Nothing is charged.", intro(booked)

    declined = lesson(starts_at: t("2026-12-16 10:00"))
    CardPayment.create!(lesson: declined, payer: declined.payer, payment_card: declined.payer.payment_cards.sole, status: "failed", amount_cents: 8000)
    Payments::HoldFailed.new(declined, now: now).call
    assert_equal "Your card failed, so this lesson was cancelled on Sat 12 Dec. Nothing is charged.", intro(declined)
  end

  test "the other parent isn't told that the payer's card failed" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    travel_to(now) { ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: now), tom, now: now) }
    CardPayment.create!(lesson: dec_19, payer: lisa, payment_card: give_card(lisa), status: "failed", amount_cents: 8000)
    Payments::HoldFailed.new(dec_19, now: now).call
    assert_equal "Your card failed, so this lesson was cancelled on Sat 12 Dec. Nothing is charged.", intro(dec_19)
    assert_equal "The payment couldn't be held, so this lesson was cancelled on Sat 12 Dec. Nothing is charged.", intro(dec_19, tom)
  end

  test "the third failed hold of a weekly lesson says the weekly lessons stopped, on that lesson and the later ones" do
    give_card(users(:ravi_nair))
    weeks = %w[2027-02-01 2027-02-08 2027-02-15 2027-02-22].map do |date|
      starts_at = t("#{date} 19:00")
      create_confirmed(learner: :ravi_nair, starts_at: starts_at, ends_at: starts_at + 1.hour,
                       recurring_series: recurring_series(:ravi_mondays), series_usual_starts_at: starts_at)
    end
    weeks.first(3).zip(%w[2027-01-27 2027-02-03 2027-02-10]).each do |week, day|
      travel_to(t("#{day} 09:00")) { Payments::HoldFailed.new(week, now: Time.current).call }
    end
    assert_equal "We couldn't hold the payment, so this lesson was cancelled on Wed 3 Feb. Nothing is charged.", intro(weeks[1])
    assert_equal "We couldn't hold the payment, so this lesson was cancelled on Wed 10 Feb. Nothing is charged. " \
                 "It was the third time, so the weekly lessons have stopped too.", intro(weeks[2])
    assert_equal "We couldn't hold the payment for 3 of the weekly lessons, so the weekly lessons have stopped. " \
                 "This lesson was cancelled on Wed 10 Feb. Nothing is charged.", intro(weeks[3])
  end

  test "a lesson the coach's holiday cancelled says whose holiday, and its dates while they cover the lesson" do
    travel_to(now) do
      Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 21), now: now).call
      assert_equal "This lesson was cancelled for Daniel's holiday, Sat 19 – Mon 21 Dec. Nothing is charged.", intro(dec_19)
      dec_19.reload.cancellation.coach_holiday.update!(starts_on: "2026-12-20")
      assert_equal "This lesson was cancelled for Daniel's holiday. Nothing is charged.", intro(dec_19)
    end
  end

  test "a week with no lesson says why, as its own page does" do
    usual = dec_19.series_usual_starts_at
    { "coach" => "Daniel skipped this week.", "taken" => "Daniel's time was taken." }.each do |reason, why|
      ActiveRecord::Base.transaction do
        Series::SkipWeek.call(dec_19.recurring_series, usual_starts_at: usual, reason: reason, now: now)
        assert_equal "This lesson was cancelled: #{why} Nothing is charged.", intro(dec_19)
        raise ActiveRecord::Rollback
      end
      [ dec_19, dec_19.recurring_series ].each(&:reload)
    end
  end

  test "a time someone else booked first says so, for a booking and for a lesson link" do
    line = "Someone else booked this time before it was confirmed. Nothing is charged."
    link = lesson(status: "waiting_for_student")
    LessonLinks::Close.call(link, kind: "another_booking_accepted", now: now)
    assert_equal line, intro(link)

    asked = lesson(starts_at: t("2026-12-16 10:00"), status: "waiting_for_coach")
    Requests::DeclineCompeting.call(daniel, starts_at: asked.starts_at, ends_at: asked.ends_at, except: nil, now: now)
    assert_equal "declined", asked.reload.status
    assert_equal line, intro(asked)
  end

  test "a lesson link nobody confirmed says so" do
    link = lesson(status: "waiting_for_student")
    LessonLinks::Close.call(link, kind: "no_answer_from_student", now: link.ends_at)
    assert_equal "This lesson wasn't confirmed before it ended. Nothing is charged.", intro(link)
  end
end
