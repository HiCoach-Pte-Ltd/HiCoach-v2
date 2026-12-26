require "test_helper"

# Midnight, 29 February and New Year (S757): a lesson that runs into the next day, a day most years don't have, and the
# first half hour of a year, when it is still last year in UTC.
class CalendarEdgesTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)
  def marcus = learners(:marcus)
  def new_year = t("2027-01-01 00:30")

  def lesson(from, to, learner: marcus, **more)
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: users(:marcus), status: "confirmed", starts_at: t(from), ends_at: t(to),
                   created_via: "student_booking", rate_cents: 8000, **coach.booked_settings, **more)
  end

  def weekly(first, starts: 420, minutes: 60)
    RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: marcus, payer: users(:marcus), weekday: first.cwday, start_minute: starts,
                            duration_minutes: minutes, starts_on: first, status: "active", rate_cents: 8000)
  end

  test "a lesson over midnight is in a day off on either of its days, and not in one that only touches it" do
    late = lesson("2027-02-03 23:30", "2027-02-04 00:30")
    to_midnight = lesson("2027-02-08 23:00", "2027-02-09 00:00")
    off = ->(day) { Coach::HolidayPreview.new(coach, starts_on: day, ends_on: day, now: t("2027-02-01 09:00")).items.map(&:lesson) }

    assert_equal [ [], [ late ], [ late ], [] ], (2..5).map { off.(Date.new(2027, 2, _1)) & [ late ] }
    assert_equal [ [ to_midnight ], [] ], (8..9).map { off.(Date.new(2027, 2, _1)) & [ to_midnight ] }
  end

  test "a lesson over midnight takes the first hour of the next day, and one to midnight doesn't" do
    coach.weekly_availabilities.create!(weekday: 4, start_minute: 0, end_minute: 60)
    free = ->(date) { Coach::FreeSlots.new(coach, date: Date.iso8601(date), length_minutes: 60, now: t("2027-02-01 09:00")).call[:slots].first.values_at(:starts_at, :state) }
    lesson("2027-02-03 23:30", "2027-02-04 00:30")
    lesson("2027-02-10 23:00", "2027-02-11 00:00")
    assert_equal [ [ "2027-02-04T00:00:00+08:00", "lesson" ], [ "2027-02-11T00:00:00+08:00", "free" ] ], [ free.("2027-02-04"), free.("2027-02-11") ]
  end

  # 29 Feb 2028 is a Tuesday.
  test "a weekly lesson on 29 February goes on the week after, and in 2027 nothing is made for that day" do
    starts = ->(series, from, to) { Series::Occurrences.new(series).between(t("#{from} 00:00"), t("#{to} 00:00")).map { _1.starts_at.to_date.iso8601 } }
    assert_equal %w[2028-02-22 2028-02-29 2028-03-07], starts.(weekly(Date.new(2028, 2, 22)), "2028-02-22", "2028-03-08")
    assert_equal %w[2027-02-22 2027-03-01], starts.(weekly(Date.new(2027, 2, 22)), "2027-02-22", "2027-03-02")
  end

  test "a card for 02/28 pays on 29 February, and not on 1 March" do
    card = PaymentCard.new(expiry_month: 2, expiry_year: 2028)
    assert_equal [ false, true ], [ card.expired?(Date.new(2028, 2, 29)), card.expired?(Date.new(2028, 3, 1)) ]
    assert PaymentCard.new(expiry_month: 2, expiry_year: 2027).expired?(Date.new(2027, 3, 1))
  end

  test "days off can start on 29 February and last a year" do
    first = Date.new(2028, 2, 29)
    refute Holidays.too_long?(first, Date.new(2029, 2, 28))
    assert Holidays.too_long?(first, Date.new(2029, 3, 1))
  end

  test "in the first half hour of the year, last night is yesterday and last year has its year" do
    said = ->(at) { Chat::Labels.short(t(at), new_year) }
    assert_equal [ "12:05 am", "Yesterday" ], [ said.("2027-01-01 00:05"), said.("2026-12-31 23:55") ]
    assert_equal [ "Sat", "25 Dec 2026" ], [ said.("2026-12-26 09:00"), said.("2026-12-25 09:00") ]
    assert_equal [ "Today", "Yesterday" ], %w[2027-01-01 2026-12-31].map { Chat::Labels.day(t("#{_1} 00:10"), new_year) }
  end

  test "in the first half hour of the year, money of last night is last year's and next month is February" do
    new_coach = coach_profiles(:new_coach)
    { "2026-12-31 23:50" => 40_000, "2027-01-01 00:10" => 7_000 }.each do |at, cents|
      CoachEarning.create!(coach_profile: new_coach, amount_cents: cents, source: "lesson_charge", earned_at: t(at))
    end
    points = Coach::EarningsTrend.new(new_coach, now: new_year).call[:points]
    assert_equal [ [ "Dec 2026", 40_000, false ], [ "Jan 2027", 7_000, true ] ], points.map { _1.values_at(:label, :cents, :so_far) }

    lesson("2027-02-01 07:00", "2027-02-01 08:00")
    assert_equal "2027-02", Coach::NextMonth.new(coach, now: new_year).call[:month]
  end

  test "the evening's list opened after midnight is of the day it was about" do
    lesson("2027-01-01 07:00", "2027-01-01 08:00")
    lesson("2027-01-02 00:00", "2027-01-02 01:00")
    assert_equal [ t("2027-01-01 07:00") ], Reminders::Briefing.items(coach, Date.new(2027, 1, 1)).map(&:starts_at)
  end
end

# Booking a lesson at 7:00 am, from the coach's page, a minute after midnight (S757).
class EarlyBookingTest < ActiveSupport::TestCase
  # Mon 14 Dec 2026, 12:30 am. Daniel works Mondays and Wednesdays from 7:00 am.
  def now = t("2026-12-14 00:30")
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(minimum_notice_hours: 0)
  end

  def book(*times, **more) = Requests::Book.new(users(:marcus), coach, times: times.map { t(_1) }, now: now, **more).call

  test "a weekly lesson from this Wednesday is a Wednesday one, and is made on Wednesdays" do
    series = book("2026-12-16 07:00", repeat: true).series.sole
    assert_equal [ 3, 420, Date.new(2026, 12, 16) ], [ series.weekday, series.start_minute, series.starts_on ]
    Requests::AcceptSeries.new(coach, series, now: now).call
    assert_equal %w[2026-12-16 2026-12-23 2026-12-30 2027-01-06], series.lessons.order(:starts_at).map { _1.starts_at.in_time_zone.to_date.iso8601 }
  end

  test "two Wednesdays picked as weekly are one weekly lesson, from the first" do
    assert_equal [ Date.new(2026, 12, 16) ], book("2026-12-30 07:00", "2026-12-16 07:00", repeat: true).series.map(&:starts_on)
  end

  test "a time of their own can be on the last of the 4 weeks and not the day after" do
    ask = ->(day) { Requests::CustomTime.read(day: day, starts: "06:00", minutes: "60").check(coach, now: now) }
    assert_equal %i[free too_far], [ ask.("2027-01-11"), ask.("2027-01-12") ]
  end
end
