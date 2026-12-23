require "test_helper"

# What cancelling does to the credit a lesson reserved, before it is cancelled (Student::CancelPage). Each
# sentence is checked against what Credits::Settle then does.
class StudentCancelPageTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)

  # Booked at the sample time, while the credit in each test can still be booked with.
  def lesson
    travel_to(now) { create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00")) }
  end

  def cost(lesson, at: now, user: sarah)
    Student::CancelPage.new(lesson.reload, scope: "this_lesson", now: at, user: user).intro_lines.first
  end

  def cancel(lesson, at: now, **more)
    travel_to(at) { Lessons::CancelByStudent.new(lesson.payer, lesson.reload, scope: "this_lesson", now: at, **more).call }
  end

  def left(at) = Credits.balance(payer_id: sarah.id, coach_profile_id: coach_profiles(:daniel).id, sport_id: sports(:tennis).id, now: at).minutes

  test "credit comes back with the last day it always had" do
    give_credit(sarah, 60, expires_on: Date.new(2026, 12, 31))
    booked = lesson
    assert_equal 0, left(now)
    assert_equal "Nothing is charged. Your 1 h of credit comes back, and still expires on 31 Dec.", cost(booked)
    cancel(booked)
    assert_equal 60, left(now)
  end

  test "a lesson paid by card says nothing about credit" do
    assert_equal "Nothing is charged.", cost(lesson)
  end

  test "a free lesson has no time by which cancelling stops being free" do
    free = travel_to(now) { create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-21 10:00"), ends_at: t("2026-12-21 11:00"), rate_cents: 0) }
    lines = ->(booked) { Student::CancelPage.new(booked, scope: "this_lesson", now: now, user: sarah).intro_lines }
    assert_equal [ "Nothing is charged." ], lines[free]
    assert_equal 2, lines[lesson].size
  end

  test "part credit: only the credit comes back, and a late cancellation takes both" do
    give_credit(sarah, 30, expires_on: Date.new(2027, 3, 1))
    booked = lesson
    assert_equal "Nothing is charged. Your 30 min of credit comes back, and still expires on 1 Mar 2027.", cost(booked)
    assert_equal "It's less than 24 hours before the lesson, so your 30 min of credit for the lesson is used and you pay S$40.",
                 cost(booked, at: t("2026-12-19 10:01"))
  end

  test "credit of two packages says how much of it expires first" do
    give_credit(sarah, 15, expires_on: Date.new(2026, 12, 31))
    give_credit(sarah, 45, expires_on: Date.new(2027, 3, 1))
    assert_equal "Nothing is charged. Your 1 h of credit comes back, and 15 min of it still expires on 31 Dec.", cost(lesson)
  end

  test "on its last day credit still comes back; the day after it doesn't, and the page says so" do
    give_credit(sarah, 60, expires_on: Date.new(2026, 12, 14))
    booked = lesson
    assert_equal "Nothing is charged. Your 1 h of credit comes back, and still expires on 14 Dec.", cost(booked, at: t("2026-12-14 23:59"))

    after = t("2026-12-15 00:00")
    assert_equal "Nothing is charged, but your 1 h of credit for the lesson doesn't come back: it expired on 14 Dec.", cost(booked, at: after)
    cancel(booked, at: after)
    assert_equal [ false, 0 ], [ booked.reload.cancellation.charged?, left(after) ]
  end

  test "credit that ran out while the page was open cancels nothing until the page is read again" do
    give_credit(sarah, 60, expires_on: Date.new(2026, 12, 14))
    booked = lesson
    shown = Student::CancelPage.new(booked.reload, scope: "this_lesson", now: t("2026-12-14 23:59"), user: sarah).shown_cost
    error = assert_raises(Requests::Refused) { cancel(booked, at: t("2026-12-15 00:01"), shown_cost: shown) }
    assert_equal "cancel_cost_changed", error.code
    assert_equal "confirmed", booked.reload.status
  end

  test "some of the credit past its last day: what comes back, then what doesn't" do
    give_credit(sarah, 15, expires_on: Date.new(2026, 12, 14))
    give_credit(sarah, 45, expires_on: Date.new(2026, 12, 31))
    booked = lesson
    after = t("2026-12-15 09:00")
    assert_equal "Nothing is charged. Your 45 min of credit comes back, and still expires on 31 Dec. " \
                 "The other 15 min doesn't come back: it expired on 14 Dec.", cost(booked, at: after)
    cancel(booked, at: after)
    assert_equal 45, left(after)
  end

  test "this and all future lessons says it for each lesson, by its own window and its own credit" do
    lisa = users(:lisa)
    series = recurring_series(:chloe_saturdays)
    weeks = series.lessons.where(status: "confirmed").order(:starts_at).to_a
    weeks.each { _1.update_columns(reserved_credit_minutes: 0) }
    give_credit(lisa, 90, expires_on: Date.new(2027, 1, 31))
    travel_to(now) { Credits::TopUp.call(CreditBatch.where(payer: lisa).order(:created_at).last) }
    page = Student::CancelPage.new(weeks.first.reload, scope: "all_later", now: now, user: lisa)
    assert_equal [ "It's less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn't come back.",
                   "Nothing is charged. Your 30 min of credit comes back, and still expires on 31 Jan 2027.",
                   "Nothing is charged." ], page.lines.map(&:cost_line)
  end

  test "the other parent reads whose credit comes back, without that parent's dates" do
    give_credit(sarah, 60, expires_on: Date.new(2026, 12, 14))
    booked = lesson
    tom = users(:lisa)
    assert_equal "Nothing is charged. Sarah's 1 h of credit comes back.", cost(booked, user: tom)
    assert_equal "Nothing is charged, but Sarah's 1 h of credit for the lesson doesn't come back: it has expired.",
                 cost(booked, at: t("2026-12-15 09:00"), user: tom)
  end
end
