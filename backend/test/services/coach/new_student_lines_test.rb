require "test_helper"

# A lesson link's "New student" reads "the student", and a line that starts with it still starts
# with a capital (issue #258): the repeating-lesson line and the holiday's line under a student.
class Coach::NewStudentLinesTest < ActiveSupport::TestCase
  test "a weekly link for a new student" do
    series = RecurringSeries.new(weekday: 1, start_minute: 19 * 60, starts_on: Date.new(2026, 12, 14))
    at = t("2026-12-14 19:00")
    lesson = Lesson.new(learner: Learner.new(name: LessonLinks::Create::NEW_STUDENT), recurring_series: series, starts_at: at, series_usual_starts_at: at)
    assert_equal "The student's lesson repeats every Mon at 7:00 pm. This one is Mon 14 Dec.",
                 Coach::LessonDetailLines.repeats(lesson, series)
    lesson.learner = Learner.new(name: "Chloe Tan")
    assert_equal "Chloe's lesson repeats every Mon at 7:00 pm. This one is Mon 14 Dec.",
                 Coach::LessonDetailLines.repeats(lesson, series)
  end

  test "a holiday's line under a new student" do
    date = Date.new(2026, 12, 28)
    assert_equal "The student's lessons resume Mon 28 Dec.",
                 Coach::HolidayLines.student(kind: :resume, date: date, learner_name: LessonLinks::Create::NEW_STUDENT, own: false)
    assert_equal "The student's lessons carry on Mon 28 Dec.",
                 Coach::HolidayLines.student(kind: :carry_on, date: date, learner_name: LessonLinks::Create::NEW_STUDENT, own: false)
  end
end
