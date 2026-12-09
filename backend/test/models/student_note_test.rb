require "test_helper"

class StudentNoteTest < ActiveSupport::TestCase
  def note(body, coach: coach_profiles(:daniel))
    StudentNote.new(coach_profile: coach, learner: learners(:chloe), body: body)
  end

  test "a note needs some text, at most 2,000 characters" do
    assert note("Backhand is getting stronger.").valid?
    assert_not note("").valid?
    assert note("a" * 2000).valid?
    assert_not note("a" * 2001).valid?
  end

  test "one note per coach and student" do
    note("First").save!
    assert_not note("Second").valid?
    assert note("Mei's own", coach: coach_profiles(:mei)).valid?
  end
end
