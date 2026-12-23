require "test_helper"

module Admin
  # What a lesson's page and a dispute's evidence say was reported.
  class LessonReportsTest < ActiveSupport::TestCase
    setup do
      @lesson = lessons(:chloe_dec_19)
      @starts = @lesson.starts_at
    end

    def lisa = users(:lisa)
    def daniel = users(:daniel)
    def rows = LessonReports.new(@lesson.reload).rows.map { [ _1.what, _1.text ] }

    test "a lesson nobody reported has none" do
      assert_empty rows
    end

    test "a no-show the coach never answered doesn't say the coach agreed" do
      NoShowReport.create!(lesson: @lesson, reported_by: lisa, reported_at: @starts + 20.minutes)
      assert_equal [ [ "Coach didn't show up, reported by the student", "The coach hasn't answered yet" ] ], rows

      NoShows::Answer.new(@lesson, agree: true, now: @starts + 14.hours).call
      assert_equal [ [ "Coach didn't show up, reported by the student", "Nobody answered in time, so it stood" ] ], rows
    end

    test "a no-show the coach agreed to says when" do
      NoShowReport.create!(lesson: @lesson, reported_by: lisa, reported_at: @starts + 20.minutes)
      travel_to(@starts + 30.minutes) { NoShows::Answer.new(@lesson, agree: true, now: Time.current, by: daniel).call }
      assert_match(/\AThe coach agreed on Sat 19 Dec, /, rows.sole.last)
    end

    test "a weather stop taken from the student's report isn't called the coach's" do
      StudentWeatherReport.create!(lesson: @lesson, reported_by: lisa, stopped_at: @starts + 30.minutes, reported_at: @starts + 31.minutes)
      Weather::AnswerStudentReport.new(@lesson, agree: true, now: @starts + 3.hours).call
      assert_equal [ "Student's weather report", "Weather stop, from the student's report" ], rows.map(&:first).sort
      assert_match(/nobody answered in time, so it stood\z/, rows.to_h["Student's weather report"])
    end

    test "both sides of a disagreement and the decision, in order" do
      Disagreement.create!(lesson: @lesson, side: "student", opened_by: lisa, opened_at: @starts + 2.hours, reason: "We stopped early.",
                           replied_by: daniel, replied_at: @starts + 3.hours, reply: "We played on.",
                           decided_by: users(:marcus), decided_at: @starts + 4.hours, decision: "It stays as it is.", outcome: "unchanged")
      assert_equal [ [ "Disagreement opened by the student", "We stopped early." ], [ "Reply", "We played on." ],
                     [ "HiCoach's decision (#{users(:marcus).name})", "It stays as it is." ] ], rows
    end
  end
end
