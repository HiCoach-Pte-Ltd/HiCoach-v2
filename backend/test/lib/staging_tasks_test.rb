require "test_helper"
require "rake"
require Rails.root.join("db/seeds/sample_world")

class StagingTasksTest < ActiveSupport::TestCase
  KEYS = %w[HICOACH_STAGING ONLY_IF_MISSING SAMPLE_COACH_PASSWORD].freeze

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("staging:sample_week")
    Rake::Task["staging:sample_week"].reenable
    @saved = KEYS.to_h { [ _1, ENV[_1] ] }
  end

  teardown { @saved.each { |key, value| ENV[key] = value } }

  def run_task(**env)
    KEYS.each { ENV[_1] = nil }
    env.each { |key, value| ENV[key.to_s] = value }
    capture_io { Rake::Task["staging:sample_week"].invoke }.first
  end

  test "refuses anywhere but the test server" do
    error = assert_raises(RuntimeError) { run_task(SAMPLE_COACH_PASSWORD: "sample-pass") }
    assert_match "HICOACH_STAGING=1", error.message
  end

  test "with ONLY_IF_MISSING it leaves an existing sample coach alone" do
    lessons_before = Lesson.count
    output = run_task(HICOACH_STAGING: "1", ONLY_IF_MISSING: "1")
    assert_match "already loaded", output
    assert_equal lessons_before, Lesson.count
  end

  test "both ways it adds the four sample coaches for Find a coach when they are missing" do
    output = run_task(HICOACH_STAGING: "1", ONLY_IF_MISSING: "1")
    assert_match "4 sample coaches", output
    assert_equal 4, User.where(email: SampleWorld::EXPLORE_EMAILS).count
    Rake::Task["staging:sample_week"].reenable
    assert_match "0 sample coaches", run_task(HICOACH_STAGING: "1", ONLY_IF_MISSING: "1")

    User.where(email: SampleWorld::EXPLORE_EMAILS).find_each { _1.coach_profile.destroy! && _1.destroy! }
    Rake::Task["staging:sample_week"].reenable
    run_task(HICOACH_STAGING: "1", SAMPLE_COACH_PASSWORD: "sample-pass")
    assert_equal 4, User.where(email: SampleWorld::EXPLORE_EMAILS).count
  end

  test "needs the sample coach's password, then loads the sample week" do
    assert_raises(RuntimeError) { run_task(HICOACH_STAGING: "1") }

    Rake::Task["staging:sample_week"].reenable
    output = run_task(HICOACH_STAGING: "1", SAMPLE_COACH_PASSWORD: "sample-pass")
    assert_match "Sample week loaded", output
    assert User.find_by(email: "daniel@example.sg").valid_password?("sample-pass")
  end
end
