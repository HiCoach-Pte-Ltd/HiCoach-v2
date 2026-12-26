require "test_helper"

# Limits in days, hours and minutes, tried a minute on either side or on the first and last day (S757). Each was one the
# tests around it only came near, so a limit a day off went unnoticed.
class TimeLimitsTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am.
  def now = t("2026-12-12 08:45")
  def today = Date.new(2026, 12, 12)
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def refused = assert_raises(Requests::Refused) { yield }.code

  # docs/data-retention.md.
  test "old records go a minute after their time is up, not a minute before" do
    chat = Conversation.create!(coach_profile: coach, person: lisa, last_message_at: now)
    kept_for = {
      90.days => ->(at) { Notification.create!(user: lisa, kind: "rain_before_lesson", created_at: at) },
      1.year => ->(at) { SecurityEvent.create!(user: lisa, kind: "sign_in", way: "google", place: "app", created_at: at) },
      2.years => ->(at) { Message.create!(conversation: chat, sent_by: "student", sender: lisa, body: "Hello", created_at: at) }
    }
    visit = ->(at) { BookingPageView.create!(coach_profile: coach, visitor: SecureRandom.uuid, viewed_at: at) }
    pairs = (kept_for.to_a << [ 2.years, visit ]).map { |time, make| [ make.(now - time - 1.minute), make.(now - time + 1.minute) ] }

    Retention.clear_old!(now: now)
    assert_equal [ [ false, true ] ] * 4, pairs.map { |pair| pair.map { _1.class.exists?(_1.id) } }
  end

  test "a report of a coach goes 2 years after the reporter closed their account, to the minute" do
    report = ProfileReport.create!(reporter: lisa, coach_profile: coach, reason: "Not a coach")
    lisa.update!(closed_at: now - 2.years + 1.minute)
    Retention.clear_old!(now: now)
    assert ProfileReport.exists?(report.id)
    Retention.clear_old!(now: now + 2.minutes)
    refute ProfileReport.exists?(report.id)
  end

  test "how fast a coach replies is rounded up to the next step, and a step's own minute is in it" do
    chat = Conversation.create!(coach_profile: coach, person: lisa, last_message_at: now)
    replies = (1..5).map { Message.create!(conversation: chat, sent_by: "coach", sender: users(:daniel), body: "Yes", created_at: now - _1.hours, reply_seconds: 60) }
    line = lambda do |minutes|
      Message.where(id: replies).update_all(reply_seconds: minutes * 60)
      Chat::ResponseTime.new(coach, now: now).line
    end

    steps = { 15 => "15 minutes", 30 => "30 minutes", 60 => "1 hour", 120 => "2 hours", 240 => "4 hours", 480 => "8 hours", 720 => "1 day" }
    steps.each_cons(2) do |(minutes, words), (_, later)|
      assert_equal [ "Usually replies within #{words}", "Usually replies within #{later}" ], [ line.(minutes), line.(minutes + 1) ]
    end
    assert_equal [ "Usually replies within 1 day", "Usually replies in more than a day" ], [ line.(720), line.(721) ]
  end

  test "a quiet iPhone is told of from 3 days on" do
    users(:daniel).calendar_connections.destroy_all
    sign_in = AllowlistedJwt.create!(user: users(:daniel), jti: SecureRandom.uuid, exp: 180.days.from_now)
    connection = CalendarConnection.create!(user: users(:daniel), provider: "iphone", phone_id: SecureRandom.uuid, allowlisted_jwt: sign_in, busy_read_at: now)
    told = lambda do |at|
      PhoneCalendars.tell_quiet(now: at)
      Notification.where(user: connection.user, kind: "calendar_quiet").count
    end
    assert_equal [ 0, 1 ], [ told.(now + 3.days - 1.minute), told.(now + 3.days + 1.minute) ]
  end

  # Money back goes the PayNow way for 90 days, then another way.
  test "PayNow takes money back for 90 days" do
    purchase = PackagePurchase.new(paynow: true, paid_at: now)
    late = ->(at) { travel_to(at) { purchase.too_late_for_paynow_back? } }
    assert_equal [ false, true ], [ late.(now + 90.days - 1.minute), late.(now + 90.days) ]
  end

  test "a card that came over from the old app has 2 weeks from the first row brought over" do
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: lisa.id, created_at: now)
    grace = ->(at) { Payments::CardGrace.on?(at) }
    assert_equal [ true, false ], [ grace.(now + 14.days - 1.minute), grace.(now + 14.days) ]
  end

  test "Home shows the lessons of the next 4 weeks" do
    ids = [ -1, 1 ].map do |minutes|
      at = now + 4.weeks + minutes.minutes
      Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "confirmed",
                     starts_at: at, ends_at: at + 1.hour, created_via: "student_booking", rate_cents: 8000, **coach.booked_settings).id
    end
    assert_equal [ true, false ], ids.map { Student::Agenda.new(users(:marcus), now: now).upcoming.map(&:id).include?(_1) }
  end

  test "a coach's hours can run to midnight, and be an hour long or more" do
    save = ->(starts, ends) { Coach::WeeklyHours.new(coach, now: now).replace!([ { "weekday" => 5, "blocks" => [ { "starts" => starts, "ends" => ends } ] } ], changed: [ 5 ]) }
    save.("23:00", "24:00")
    assert_equal [ 23 * 60, 24 * 60 ], coach.weekly_availabilities.where(weekday: 5).pick(:start_minute, :end_minute)
    assert refused { save.("22:00", "22:45") }
    save.("22:00", "23:00")
    refute WeeklyAvailability.new(coach_profile: coach, weekday: 5, start_minute: 23 * 60, end_minute: 24 * 60 + 1).valid?
  end

  test "days off are listed through their last day" do
    days_off(today, today)
    assert_equal today.iso8601, Coach::HolidayList.new(coach, now: now).call.first[:starts_on]
    students_days_off(today, today, coach_profile: coach)
    assert_equal 1, StudentHolidays.set_by_coach(coach, now: now).size
  end

  test "days off can't share a day with others, the first or the last one either" do
    ours = days_off(today + 1, today + 1)
    days_off(today + 3, today + 5)
    theirs = students_days_off(today + 1, today + 1)
    students_days_off(today + 3, today + 5)
    ours_on = ->(first, last) { Holidays::Change.new(ours, starts_on: first, ends_on: last, now: now).preview }
    theirs_on = ->(first, last) { StudentHolidays::Change.new(theirs, by: lisa, dates: [ first, last ], now: now).preview }

    [ ours_on, theirs_on ].each do |review|
      assert_equal %w[holiday_overlaps holiday_overlaps], [ refused { review.(today + 1, today + 3) }, refused { review.(today + 5, today + 6) } ]
      assert review.(today + 1, today + 2)
      assert review.(today + 6, today + 7)
    end
  end

  test "a place is given by itself until 3 hours before the class" do
    group_class = GroupClass.new(status: "open", starts_at: now)
    assert_equal [ true, false ], [ now - 3.hours, now - 3.hours + 1.minute ].map { GroupClasses::WaitingList.gives?(group_class, _1) }
  end

  test "the weeks counted leave out one on the last day of a holiday, or on its first" do
    series = RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: chloe, payer: lisa, weekday: 1, start_minute: 420, duration_minutes: 60,
                                     starts_on: "2027-02-01", ends_on: "2027-02-22", status: "active", rate_cents: 8000)
    days_off(Date.new(2027, 1, 30), Date.new(2027, 2, 1))
    days_off(Date.new(2027, 2, 22), Date.new(2027, 2, 23))
    left = Series::Ending.summary(series, from: series.first_starts_at)
    assert_equal [ t("2027-02-08 07:00"), t("2027-02-15 07:00"), 2 ], [ left.first_at, left.last_at, left.lessons ]
  end

  test "a coach who books for themself right before or after a lesson they teach isn't told of it" do
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "confirmed", starts_at: t("2027-02-02 09:00"),
                   ends_at: t("2027-02-02 10:00"), created_via: "student_booking", rate_cents: 8000, **coach.booked_settings)
    myself = Learner.create!(name: "Daniel Reyes", user: users(:daniel))
    said = ->(from, to) { Student::OtherPlans.new(users(:daniel), myself, coach_profiles(:mei), [ [ t("2027-02-02 #{from}"), t("2027-02-02 #{to}") ] ]).line }
    assert_equal [ nil, nil ], [ said.("08:00", "09:00"), said.("10:00", "11:00") ]
    assert_match(/a lesson with Marcus/, said.("08:00", "09:01"))
  end

  # Everything before the last day is a holiday.
  test "the last day of each list of times is in it" do
    free_only_on = lambda do |day, away_from|
      days_off(away_from, day - 1)
      coach.weekly_availabilities.destroy_all
      coach.weekly_availabilities.create!(weekday: day.cwday, start_minute: 420, end_minute: 480)
    end

    free_only_on.(Date.new(2027, 1, 8), today)
    assert_equal t("2027-01-08 07:00"), Coach::NextFreeTime.call(coach, length_minutes: 60, now: now)
    assert_equal 1.hour, Coach::OpenHours.new(coach, taught: Coach::TaughtTime.new(coach, now: now), now: now).ahead(Date.new(2027, 1, 8)).open

    free_only_on.(Date.new(2027, 1, 9), Date.new(2027, 1, 8))
    boxing_day = SkippedWeeks.for_user(lisa, now: now).find { _1.starts_at == t("2026-12-26 11:00") }
    assert_equal [ "Sat 9 Jan" ], Student::SkippedWeekPage.new(boxing_day, lisa, now: now).days.map(&:label)

    free_only_on.(Date.new(2027, 1, 14), Date.new(2027, 1, 9))
    assert_equal [ "Thu 14 Jan" ], Student::MovePage.new(lessons(:chloe_dec_19), lisa, now: now).days.map(&:label)
  end

  test "a custom time opens on the last day of the 4 weeks when it is asked for" do
    last = Requests::Book.last_date(now)
    opens = ->(day) { Student::CustomTimePage.new(coach, lisa, now: now, day: day.iso8601).time.starts_at.to_date }
    assert_equal [ last, false ], [ opens.(last), opens.(last + 1) == last + 1 ]
  end

  test "the coach's schedule shows a holiday that ends on its first day or starts on its last" do
    first, last = Date.new(2027, 2, 1), Date.new(2027, 2, 7)
    [ first - 1, first, last, last + 1 ].each { days_off(_1, _1) }
    shown = Coach::Schedule.new(coach, from: first, to: last, now: now).call[:holidays].map { _1[:starts_on] }
    assert_equal [ first, last ].map(&:iso8601), shown
  end

  def days_off(first, last) = CoachHoliday.create!(coach_profile: coach, starts_on: first, ends_on: last)
  def students_days_off(first, last, **more) = StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: first, ends_on: last, **more)
end
