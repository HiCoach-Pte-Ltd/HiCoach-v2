require "test_helper"

# More limits tried a minute on either side, and last days (S757): how long a sign-in, an invitation or a notice stands, the
# 24 hours of days off and of a lesson the coach confirms, and the end of a month.
class ExactLimitsTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am.
  def now = t("2026-12-12 08:45")
  def today = Date.new(2026, 12, 12)
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  def lesson(from, **more)
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "confirmed", starts_at: t(from),
                   ends_at: t(from) + 1.hour, created_via: "student_booking", rate_cents: 8000, **coach.booked_settings, **more)
  end

  test "a sign-in used now stands for 30 days, moved once a day, and has ended at its own minute" do
    sign_in = AllowlistedJwt.create!(user: lisa, jti: SecureRandom.uuid, exp: now + 30.days)
    use = ->(at) { sign_in.used!(now + 1.year, now: at).then { [ _1, sign_in.reload.exp ] } }
    assert_equal [ true, now + 30.days ], use.(now + 1.day - 1.minute)
    assert_equal [ true, now + 31.days ], use.(now + 1.day)
    sign_in.update!(exp: now + 30.days)
    assert_equal [ false, now + 30.days ], use.(now + 30.days)
    assert_equal [ true, now + 60.days - 1.minute ], use.(now + 30.days - 1.minute)
  end

  test "two accounts can be joined for 7 days, and somebody invited stays on the list for 90" do
    join = AccountJoin.create!(first: lisa, second: users(:marcus), started_by: users(:daniel), created_at: now)
    open = ->(at) { travel_to(at) { AccountJoin.open.exists?(join.id) } }
    assert_equal [ true, false ], [ open.(now + 7.days - 1.minute), open.(now + 7.days + 1.minute) ]

    invited = InvitedStudent.create!(coach_profile: coach, name: "Ben", mobile: "91234567", created_at: now)
    listed = ->(at) { InvitedStudent.current(at).exists?(invited.id) }
    assert_equal [ true, false ], [ listed.(now + 90.days - 1.minute), listed.(now + 90.days + 1.minute) ]
  end

  test "the coach can answer a weather report until an hour after the lesson" do
    report = StudentWeatherReport.new(lesson: lesson("2026-12-15 09:00"))
    assert_equal t("2026-12-15 11:00"), report.answer_by
  end

  # Daniel's Christmas holiday skipped Chloe's lesson of Sat 26 Dec, 11:00 am.
  test "a week comes back when days off are taken away more than 24 hours before it, and not later" do
    coach_back = ->(at) { Holidays::Change.new(coach_holidays(:daniel_christmas), now: t(at), starts_on: Date.new(2026, 12, 24), ends_on: Date.new(2026, 12, 25)).preview[:back].size }
    assert_equal [ 1, 0 ], [ coach_back.("2026-12-25 10:59"), coach_back.("2026-12-25 11:00") ]

    StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2027, 1, 1), ends_on: Date.new(2027, 1, 2), now: now).call
    holiday = StudentHoliday.find_by!(learner: chloe, starts_on: "2027-01-01")
    student_back = ->(at) { StudentHolidays::Change.new(holiday, by: lisa, dates: [ Date.new(2027, 1, 1), Date.new(2027, 1, 1) ], now: t(at)).preview.back.size }
    assert_equal [ 1, 0 ], [ student_back.("2027-01-01 10:59"), student_back.("2027-01-01 11:00") ]
  end

  test "a coach can confirm a lesson from exactly 24 hours ahead" do
    CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 600, added_at: now, expires_on: "2030-01-01")
    why = lambda do |at|
      Lessons::BookConfirmed.why_not(coach, Lessons::BookConfirmed::Asked.new(learner: chloe, payer: lisa, sport: sports(:tennis), starts_at: at, minutes: 60, repeats: false,
                                                                               student_picks: false, quote: Struct.new(:cents).new(0)), now: now)&.first
    end
    assert_equal [ "confirm_notice", nil ], [ why.(now + 24.hours - 1.minute), why.(now + 24.hours) ]
  end

  test "Home says for 7 days that something wasn't booked" do
    Lesson.update_all(created_at: now - 1.day)
    asked = lesson("2027-01-05 09:00", status: "declined", created_at: now - 1.hour)
    Notification.create!(user: users(:marcus), kind: "booking_declined", lesson: asked, created_at: now)
    said = ->(at) { Student::Agenda.new(users(:marcus), now: at).not_booked.size }
    assert_equal [ 1, 0 ], [ said.(now + 7.days - 1.minute), said.(now + 7.days + 1.minute) ]
  end

  # Sat 9 Jan 2027 is the last of the 4 weeks to book, Thu 14 Jan the last to move a lesson to.
  test "the last day that can be booked, or moved to, is offered and taken" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    [ 4, 6 ].each { coach.weekly_availabilities.create!(weekday: _1, start_minute: 360, end_minute: 420) }
    page = Student::BookingPage.new(coach, users(:marcus), now: now)
    assert_equal "day-2027-01-09", page.days.last.id
    assert Requests::Book.new(users(:marcus), coach, times: [ t("2027-01-09 06:00") ], now: now).call

    offered = ->(at) { Coach::RescheduleOptions.offered?(coach, lessons(:chloe_dec_19), t(at), now: now) }
    assert_equal [ true, false ], [ offered.("2027-01-14 06:00"), offered.("2027-01-16 06:00") ]
  end

  test "a month has its first and last day, and not the first minute of the next" do
    period = ->(key, day) { Coach::InsightsPeriod.new(key, first_on: Date.new(2026, 11, 5), today: Date.iso8601(day)) }
    assert_equal [ true, false ], %w[2026-12-31 2027-01-01].map { period.("2026-12", _1).now? }
    assert_equal %w[2026-11 2026-12 2026-12], %w[2026-11 2026-12 2027-01].map { period.(_1, "2026-12-31").key }

    december = -> { Coach::HomeSummary.new(coach, now: now).call.dig(:month, :booked_cents) }
    before = december.call
    lesson("2027-01-01 00:00")
    assert_equal before, december.call
    lesson("2026-12-31 23:00")
    assert_operator december.call, :>, before
  end

  test "a student's week on the last day of the coach's or their own days off isn't one to come" do
    to_come = -> { Coach::WeeksAhead.new(coach, range: t("2027-02-01 00:00")...t("2027-03-01 00:00")).to_come.select { _1.learner == chloe }.map { _1.starts_at.day } }
    assert_equal [ 6, 13, 20, 27 ], to_come.call
    CoachHoliday.create!(coach_profile: coach, starts_on: "2027-02-11", ends_on: "2027-02-13")
    StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: "2027-02-18", ends_on: "2027-02-20")
    assert_equal [ 6, 27 ], to_come.call
    assert_empty Coach::WeeksAhead.new(coach, range: t("2027-02-20 00:00")...t("2027-02-21 00:00")).to_come.select { _1.learner == chloe }, "asked for from that day on"
  end

  test "a weekly lesson has a lesson on its own last day" do
    series = recurring_series(:chloe_saturdays)
    series.update!(ends_on: "2027-02-13")
    weeks = Series::Occurrences.new(series.reload)
    assert_equal [ 6, 13 ], weeks.between(t("2027-02-01 00:00"), t("2027-03-01 00:00")).map { _1.starts_at.in_time_zone.day }
    assert_equal [ true, false ], [ 13, 20 ].map { weeks.for_usual(t("2027-02-#{_1} 11:00")).present? }
  end
end
