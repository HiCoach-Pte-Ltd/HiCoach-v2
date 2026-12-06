require "test_helper"
require "rake"

class DevTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("dev:answer_reschedule")
    Rake::Task["dev:answer_reschedule"].reenable
  end

  def proposal
    Reschedules::Propose.new(coach_profiles(:daniel), lessons(:chloe_today), starts_at: t("2026-12-13 09:00"), now: t("2026-12-12 08:45")).call
  end

  def run_task(answer, lesson: lessons(:chloe_today))
    travel_to(t("2026-12-12 09:00")) do
      Rails.env.stub(:development?, true) { capture_io { Rake::Task["dev:answer_reschedule"].invoke(lesson.id, answer) } }
    end
  end

  test "the development command refuses outside development" do
    proposal
    Rails.env.stub(:development?, false) { assert_raises(RuntimeError) { Rake::Task["dev:answer_reschedule"].invoke(lessons(:chloe_today).id, "accept") } }
    assert_equal "waiting", RescheduleRequest.last.status
  end

  test "accept plays the student's yes: the lesson moves" do
    request = proposal
    run_task("accept")
    assert_equal [ "accepted", users(:lisa) ], [ request.reload.status, request.answered_by ]
    assert_equal t("2026-12-13 09:00"), lessons(:chloe_today).reload.starts_at
  end

  test "decline leaves the lesson where it is" do
    request = proposal
    run_task("decline")
    assert_equal "declined", request.reload.status
    assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
  end

  test "without a waiting request from the coach, or with another answer, it fails" do
    assert_raises(ActiveRecord::RecordNotFound) { run_task("accept", lesson: lessons(:alex_next_sunday)) }
    proposal
    Rake::Task["dev:answer_reschedule"].reenable
    assert_raises(ArgumentError) { run_task("maybe") }
  end
end
