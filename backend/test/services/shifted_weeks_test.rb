require "test_helper"

# How a week is named once the weekly lesson is on another day (spec, "Changing a series for a period"): by the
# day its lesson is on now, not its usual date, which never changes. Sat 12 Dec 2026, 8:45 am: Chloe's Saturday
# 11:00 am lessons with Daniel have moved for good to Fridays at 4:30 pm, from Fri 18 Dec.
class ShiftedWeeksTest < ActiveSupport::TestCase
  EARLIER = (18.5).hours

  def now = t("2026-12-12 08:45")
  def series = recurring_series(:chloe_saturdays)
  def lesson(name) = Lesson.find(lessons(name).id)
  def details(name) = Coach::LessonDetails.new(coach_profiles(:daniel), lesson(name), now: now).call

  setup do
    SeriesPeriod.create!(recurring_series: series, from_on: Date.new(2026, 12, 19), until_on: nil, offset_minutes: -EARLIER.in_minutes.to_i)
    %i[chloe_dec_19 chloe_jan_2].each { |name| lesson(name).then { _1.update!(starts_at: _1.starts_at - EARLIER, ends_at: _1.ends_at - EARLIER) } }
  end

  def weeks_to_skip = details(:chloe_dec_19)[:series][:skip_choices].map { _1.except(:shown) }

  test "the coach's lists of weeks to skip and of dates to change until name the new days" do
    said = details(:chloe_dec_19)[:series]
    assert_equal({ date: "2026-12-19", label: "Fri 18 Dec", penalty_line: nil }, weeks_to_skip.first)
    assert_includes weeks_to_skip, { date: "2027-01-02", label: "Fri 1 Jan", penalty_line: nil }
    # Not Fri 25 Dec: Daniel is away, so that week is skipped.
    assert_equal({ date: "2027-01-02", label: "Fri 1 Jan", caption: "After it, Chloe's lessons go back to Fridays at 4:30 pm." },
                 said[:until_choices].first)
  end

  test "a week moved by itself is named by its own day" do
    lesson(:chloe_jan_2).update!(starts_at: t("2026-12-30 10:00"), ends_at: t("2026-12-30 11:00"))
    assert_includes weeks_to_skip, { date: "2027-01-02", label: "Wed 30 Dec", penalty_line: nil }

    lesson(:chloe_jan_2).update!(starts_at: t("2026-12-13 08:00"), ends_at: t("2026-12-13 09:00"))
    assert_includes weeks_to_skip,
                    { date: "2027-01-02", label: "Sun 13 Dec", penalty_line: "You get 1 penalty point for Sun 13 Dec, because the lesson is less than 24 hours away." }
  end

  test "the student's page for moving until a date names them too" do
    page = Student::MovePage.new(lesson(:chloe_dec_19), users(:lisa), scope: "until", now: now)
    assert_equal [ "2027-01-02", "Fri 1 Jan" ], page.until_choices.first
    page = Student::MovePage.new(lesson(:chloe_dec_19), users(:lisa), scope: "until", until_on: Date.new(2027, 1, 2), now: now)
    assert_equal "Move the lessons from Fri 18 Dec to Fri 1 Jan", page.title
    assert_equal "From Fri 18 Dec until Fri 1 Jan. After that, back to Fridays at 4:30 pm.", page.intro_lines.first
  end

  test "the weeks a change leaves out are named by the new days on both sides" do
    request = RescheduleRequest.create!(lesson: lesson(:chloe_dec_19), requested_by: users(:lisa), scope: "all_later", status: "waiting",
                                        new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
    request.reschedule_request_weeks.create!(usual_starts_at: t("2027-01-02 11:00"), choice: "skip")
    assert_equal "Skipped: Fri 1 Jan.", Coach::LessonDetailLines.skipped(request)
    assert_equal [ "No lesson in the week of Fri 1 Jan: Daniel isn't free at the new time." ], Student::ChangeLines.weeks(request)
  end

  test "another time for a skipped week is instead of the lesson that was skipped" do
    Series::SkipWeek.call(series, usual_starts_at: t("2027-01-02 11:00"), reason: "coach", by: users(:daniel), now: now)
    make_up = lesson(:chloe_dec_19)
    make_up.update!(recurring_series: nil, series_usual_starts_at: nil, make_up_series: series, make_up_usual_starts_at: t("2027-01-02 11:00"))
    assert_equal "Instead of Chloe's Fri 1 Jan lesson, which was skipped.", Coach::LessonDetailLines.make_up(make_up)
    assert_equal "Instead of Chloe's weekly lesson on Fri 1 Jan, which was skipped.",
                 Student::LessonPage.new(make_up, users(:lisa), now: now).send(:make_up_line)
  end
end

# A change that leaves out a week whose new time is taken.
class TakenWeekSkippedTest < ActiveSupport::TestCase
  test "the payer is told the day of the lesson that is off, and the coach why" do
    now = t("2026-12-12 08:45")
    series = recurring_series(:chloe_saturdays)
    SeriesPeriod.create!(recurring_series: series, from_on: Date.new(2026, 12, 19), until_on: nil, offset_minutes: 22 * 60)
    Series::SkipWeek.call(series, usual_starts_at: t("2027-01-02 11:00"), reason: "taken", now: now)
    assert_equal [ "2027-01-02", "2027-01-02T11:00:00+08:00" ],
                 Notification.find_by!(kind: "week_skipped").data.values_at("date", "starts_at")
    said = Coach::LessonDetails.new(coach_profiles(:daniel), lessons(:chloe_jan_2).reload, now: now).call
    assert_includes said[:cancellation].values, "This week was skipped, because the time was taken. Lisa isn't charged."
  end
end
