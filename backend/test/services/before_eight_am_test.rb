require "test_helper"

# Before 8:00 am in Singapore it is still the day before in UTC, which is how the database keeps every time. Nearly every
# other test has lessons and presses later in the day, so a day read in UTC went unnoticed there (S757).
class EarlyWeeklyLessonTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 6:00 am. Chloe's weekly lesson with Daniel is on Saturdays at 7:00 am, not 11:00 am.
  EARLIER = 4.hours

  def now = t("2026-12-12 06:00")
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def series = recurring_series(:chloe_saturdays)
  def lesson(name) = Lesson.find(lessons(name).id)
  def details(name) = Coach::LessonDetails.new(coach, lesson(name), now: now).call

  setup do
    series.update!(start_minute: 7 * 60)
    %i[chloe_today chloe_dec_19 chloe_jan_2].each do |name|
      lesson(name).then { _1.update!(starts_at: _1.starts_at - EARLIER, ends_at: _1.ends_at - EARLIER, series_usual_starts_at: _1.starts_at - EARLIER) }
    end
  end

  def ask(name, starts_at, scope: "this_lesson", until_on: nil, by: lisa)
    RescheduleRequest.create!(lesson: lesson(name), requested_by: by, scope: scope, until_on: until_on, status: "waiting",
                              new_starts_at: starts_at, new_ends_at: starts_at + 1.hour)
  end

  test "both sides read Saturdays wherever the weekly lesson is named" do
    assert_equal "The weekly lesson stays on Saturdays at 7:00 am.", Coach::RescheduleLines.scope_line(lesson(:chloe_dec_19))
    assert_equal "From Sat 19 Dec until Sat 2 Jan. After that, back to Saturdays at 7:00 am.",
                 Coach::RescheduleLines.period(lesson(:chloe_dec_19), Date.new(2027, 1, 2))
    assert_equal({ date: "2027-01-02", label: "Sat 2 Jan", caption: "After it, Chloe's lessons go back to Saturdays at 7:00 am." },
                 details(:chloe_dec_19)[:series][:until_choices].first)
    assert_equal "Chloe's weekly lesson on Saturdays at 7:00 am stops, and you can give the time to someone else.",
                 Coach::CancellationPreview.new(coach, lesson(:chloe_dec_19), reason: "other", scope: "all_later", now: now).call[:outcome].first
    assert_includes Student::MovePage.new(lesson(:chloe_dec_19), lisa, scope: "all_later", now: now).intro_lines.join(" "), "Saturdays at 7:00 am"
  end

  test "a change to Sundays at 7:00 am says the right days, and moves the right weeks" do
    request = ask(:chloe_dec_19, t("2026-12-20 07:00"), scope: "until", until_on: Date.new(2027, 1, 2), by: users(:daniel))
    assert_equal "From Sun 20 Dec until Sun 3 Jan, every Sun at 7:00 am. After that, back to Saturdays at 7:00 am.", Student::ChangeLines.change(request)
    assert_equal "Chloe's lessons stay on Saturdays at 7:00 am until Lisa answers.",
                 details(:chloe_dec_19)[:reschedule][:lines].find { _1.include?("stay on") }.to_s[/\A.*?answers\./]

    # Marcus had asked for the last of those Sundays.
    asked = Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "waiting_for_coach",
                           starts_at: t("2027-01-03 07:00"), ends_at: t("2027-01-03 08:00"), created_via: "student_booking", rate_cents: 8000, **coach.booked_settings)
    Reschedules::Answer.new(request, by: lisa, accept: true, now: now).call
    assert_equal "declined", asked.reload.status
    period = SeriesPeriod.sole
    assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 2), 24 * 60 ], [ period.from_on, period.until_on, period.offset_minutes ]
    assert_equal [ t("2026-12-20 07:00"), t("2027-01-03 07:00") ], [ lesson(:chloe_dec_19).starts_at, lesson(:chloe_jan_2).starts_at ]
  end

  test "a change waiting on one week keeps the later weeks from being moved, and not the earlier ones" do
    ask(:chloe_dec_19, t("2026-12-20 07:00"), scope: "until", until_on: Date.new(2027, 1, 2))
    refused = ->(name) { Coach::RescheduleOptions.refuse_if_series_change_waiting!(lesson(name), covering_only: true) }
    assert_raises(Requests::Refused) { refused.(:chloe_jan_2) }
    assert_nil refused.(:chloe_today)
  end

  # Sat 26 Dec is in Daniel's holiday.
  test "a week taken at the new time is skipped by its own date" do
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "confirmed",
                   starts_at: t("2027-01-03 07:00"), ends_at: t("2027-01-03 08:00"), created_via: "student_booking", rate_cents: 8000, **coach.booked_settings)
    request = Reschedules::Propose.new(coach, lesson(:chloe_dec_19), starts_at: t("2026-12-20 07:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                                       weeks: [ { "date" => "2027-01-02", "choice" => "skip" } ], now: now).call
    assert_equal [ "2026-12-26", "2027-01-02" ], details(:chloe_dec_19)[:reschedule][:skipped_dates]
    Reschedules::Answer.new(request, by: lisa, accept: true, now: now).call
    assert_equal [ t("2026-12-26 07:00"), t("2027-01-02 07:00") ], series.series_weeks.where(status: "skipped", reason: "taken").order(:usual_starts_at).pluck(:usual_starts_at)
  end

  test "days off skip the weeks inside them, first and last day included, and no others" do
    learner = learners(:chloe)
    on = Date.new(2026, 12, 19)
    away = ->(first, last) { StudentHolidays::Plan.new(lisa, learners: [ learner ], starts_on: first, ends_on: last, now: now).items.map(&:starts_at) }
    assert_equal [ t("2026-12-19 07:00") ], away.(on, on)
    assert_empty away.(on - 1, on - 1)
    assert_equal [ t("2026-12-19 07:00") ], Coach::HolidayPreview.new(coach, starts_on: on, ends_on: on, now: now).items.map(&:starts_at)
  end

  test "a new weekly lesson at 7:00 am is a Monday lesson on its page, in the message and when it is declined" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: "2026-12-14T07:00:00+08:00",
                                              duration_minutes: 60, repeats: true, place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
    link = LessonLinks::Create.new(coach, params, now: now).call
    first = link.first_lesson

    assert_equal [ 1, Date.new(2026, 12, 14) ], [ link.recurring_series.weekday, link.recurring_series.starts_on ]
    assert_equal "Mondays at 7:00 am, from Mon 14 Dec", LessonLinks::Page.new(link, lisa, now: now).rows.to_h["When"]
    assert_includes LessonLinks::Share.call(link)[:message], "Chloe's weekly lesson with me: Mondays at 7:00 am from Mon 14 Dec, at Condo court."
    assert_equal "Lisa declined the weekly lesson, Mondays at 7:00 am.", LessonLinks::Decline.coach_line(link, first, lisa)
  end
end

# The same for a group class every Wednesday at 7:00 am.
class EarlyWeeklyClassTest < ActiveSupport::TestCase
  def now = t("2026-12-12 06:00")
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @first = GroupClasses::Create.new(coach, params, now: now).call
    @series = @first.group_class_series
  end

  def params(**more)
    ActionController::Parameters.new({ starts_at: "2026-12-16T07:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
                                       capacity: 2, title: "Clinic", rates: rates(6000) }.merge(more))
  end

  def rates(cents) = [ { students: 1, hourly_rate_cents: cents }, { students: 2, hourly_rate_cents: 5000 } ]
  def week(date) = @series.group_classes.find_by!(starts_at: t("#{date} 07:00"))
  def cancel(group_class, scope) = GroupClasses::Cancel.new(coach, group_class, scope: scope, reason: "other", detail: nil, note: nil, now: now).call

  test "it is a Wednesday class, on its page and when it ends" do
    assert_equal [ 3, Date.new(2026, 12, 16), "Every Wednesday" ], [ @series.weekday, @series.starts_on, @series.repeats_line ]
    assert_equal "/g/#{@first.shared_code}?week=2026-12-16", GroupClasses::Page.week_path(@first)

    # Cancelled from 30 Dec: 23 Dec is the last one, and the class runs until the day before 30 Dec.
    travel_to(now) { cancel(week("2026-12-30"), "all_later") }
    assert_equal [ Date.new(2026, 12, 29), Date.new(2026, 12, 23), "active" ], @series.reload.then { [ _1.ends_on, _1.last_class_on, _1.status ] }
  end

  test "it can't end the day before its first class" do
    assert_equal "class_ends_on", assert_raises(Requests::Refused) { GroupClasses::Form.new(coach, params(ends_on: "2026-12-15"), now: now) }.code
    assert GroupClasses::Form.new(coach, params(ends_on: "2026-12-16"), now: now)
  end

  # The earliest day a higher price can start is 27 Dec, so the class of Wed 30 Dec is the first with it.
  test "a higher price asked for from the 30th starts on the 30th" do
    GroupClasses::ChangeTerms.new(@first, ActionController::Parameters.new(rates: rates(7000), starts_on: "2026-12-30"), now: now).call
    assert_equal({ "2026-12-23" => 6000, "2026-12-30" => 7000 }, %w[2026-12-23 2026-12-30].index_with { GroupClasses::Price.cents(week(_1), 1) })
  end

  test "a student who leaves on the 23rd has that day's class, and no later one" do
    member = @series.members.create!(learner: learners(:chloe), payer: users(:lisa), leaves_on: "2026-12-23")
    assert_equal [ true, false ], %w[2026-12-23 2026-12-24].map { member.there_on?(Date.iso8601(_1)) }
  end
end

# The first hours of a day: a page opened, or a button pressed, at half past midnight.
class JustAfterMidnightTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 12:30 am: in UTC it is still Fri 11 Dec.
  def now = t("2026-12-12 00:30")
  def today = Date.new(2026, 12, 12)
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  def days_off(first, last) = CoachHoliday.create!(coach_profile: coach, starts_on: first, ends_on: last)
  def students_days_off(first, last, **more) = StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: first, ends_on: last, **more)

  test "yesterday's days off are over, on both sides, and today's are on" do
    [ today - 1, today ].each { |day| [ days_off(day, day), students_days_off(day, day, coach_profile: coach) ] }

    assert_equal [ today.iso8601, true, false ], Coach::HolidayList.new(coach, now: now).call.first.values_at(:starts_on, :on_now, :first_day_stays)
    assert_equal [ today ], StudentHolidays.set_by_coach(coach, now: now).map(&:starts_on)
    assert_equal [ [ today.iso8601, false ] ], Student::HolidaysPage.new(lisa, now: now).rows.map { [ _1.starts_on, _1.first_day_stays ] }
  end

  test "days off that began yesterday keep that day, and ones from today go whole" do
    { today - 1 => [ today - 1, today - 1 ], today => nil }.each do |first, kept|
      Holidays::Change.new(days_off(first, today + 1), now: now).call
      left = [ CoachHoliday.where(coach_profile: coach, starts_on: first) ]
      theirs = students_days_off(first, today + 1)
      StudentHolidays::Change.new(theirs, by: lisa, now: now).call
      left << StudentHoliday.where(id: theirs.id)
      assert_equal [ kept, kept ], left.map { _1.pick(:starts_on, :ends_on) }
    end
  end

  test "days off can start and end today, not yesterday" do
    ours = days_off(today + 1, today + 2)
    theirs = students_days_off(today + 1, today + 2)
    ours_from = ->(day) { Holidays::Change.new(ours, starts_on: day, ends_on: day, now: now).preview }
    theirs_from = ->(day) { StudentHolidays::Change.new(theirs, by: lisa, dates: [ day, day ], now: now).preview }
    [ ours_from, theirs_from ].each do |review|
      assert review.(today)
      assert_equal "invalid_date", assert_raises(Requests::Refused) { review.(today - 1) }.code
    end
  end

  # Fri 11 Dec is Daniel's day off, Sat 12 Dec starts at 7:00 am.
  test "the picker's days, the first free hour and the last day to book count from today" do
    assert_equal Date.new(2027, 1, 9), Requests::Book.last_date(now)
    assert_equal Date.new(2027, 1, 14), Coach::RescheduleOptions.last_date(now)
    assert_equal t("2026-12-12 07:00"), Coach::NextFreeTime.call(coach, length_minutes: 60, now: now)
  end

  test "hours for one date stay listed through that day" do
    [ today - 1, today ].each { SingleDateHours.create!(coach_profile: coach, on: _1, start_minute: 540, end_minute: 600) }
    assert_equal [ today.iso8601 ], Coach::WeeklyHours.new(coach, now: now).call[:other_dates].map { _1[:date] }
  end

  test "on the 1st, the outlook opens on the new month" do
    assert_equal "2027-01", Coach::StudentsAway.new(coach, now: t("2027-01-01 00:30")).call[:period]
  end
end

# A card works to the last minute of its month in Singapore, and not to 8:00 am the next day.
class CardMonthTest < ActiveSupport::TestCase
  test "a card for 12/26 stops at midnight on New Year's Day" do
    lisa = users(:lisa)
    PaymentCard.where(user: lisa).delete_all
    PaymentCard.create!(user: lisa, consent_id: "cst_12_26", last4: "4242", expiry_month: 12, expiry_year: 2026)
    travel_to(t("2026-12-31 23:59")) { assert lisa.reload.usable_card }
    travel_to(t("2027-01-01 00:01")) { assert_nil lisa.reload.usable_card }
  end
end
