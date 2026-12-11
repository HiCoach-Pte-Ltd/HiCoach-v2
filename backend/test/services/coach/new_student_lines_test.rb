require "test_helper"

# A lesson link's "New student" reads "the student", and a line that starts with it still starts
# with a capital (issue #258): the repeating-lesson line and the holiday's line under a student.
class Coach::NewStudentLinesTest < ActiveSupport::TestCase
  Learner = Struct.new(:name)
  Lesson = Struct.new(:learner, :starts_at)
  Series = Struct.new(:weekday, :start_minute, :ends_on)

  test "a weekly link for a new student" do
    lesson = Lesson.new(Learner.new(LessonLinks::Create::NEW_STUDENT), t("2026-12-14 19:00"))
    assert_equal "The student's lesson repeats every Mon at 7:00 pm. This one is Mon 14 Dec.",
                 Coach::LessonDetailLines.repeats(lesson, Series.new(1, 19 * 60, nil))
    lesson.learner = Learner.new("Chloe Tan")
    assert_equal "Chloe's lesson repeats every Mon at 7:00 pm. This one is Mon 14 Dec.",
                 Coach::LessonDetailLines.repeats(lesson, Series.new(1, 19 * 60, nil))
  end

  test "a holiday's line under a new student" do
    date = Date.new(2026, 12, 28)
    assert_equal "The student's lessons resume Mon 28 Dec.",
                 Coach::HolidayLines.student(kind: :resume, date: date, learner_name: LessonLinks::Create::NEW_STUDENT, own: false)
    assert_equal "The student's lessons carry on Mon 28 Dec.",
                 Coach::HolidayLines.student(kind: :carry_on, date: date, learner_name: LessonLinks::Create::NEW_STUDENT, own: false)
  end
end
