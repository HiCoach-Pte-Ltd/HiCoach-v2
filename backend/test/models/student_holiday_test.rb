require "test_helper"

class StudentHolidayTest < ActiveSupport::TestCase
  test "a student holiday set by a coach names the coach; one set by the student does not" do
    by_coach = StudentHoliday.new(learner: learners(:priya), starts_on: "2026-12-20", ends_on: "2026-12-27",
                                  set_by: users(:daniel), coach_profile: coach_profiles(:daniel))
    assert by_coach.valid?
    assert by_coach.set_by_coach?

    by_student = StudentHoliday.new(learner: learners(:priya), starts_on: "2026-12-20", ends_on: "2026-12-27",
                                    set_by: users(:priya))
    assert by_student.valid?
    assert_not by_student.set_by_coach?
  end

  test "ends on or after it starts" do
    assert_not StudentHoliday.new(learner: learners(:priya), set_by: users(:priya),
                                  starts_on: "2026-12-27", ends_on: "2026-12-20").valid?
  end
end
