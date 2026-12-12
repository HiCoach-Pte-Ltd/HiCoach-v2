require "test_helper"
require "rake"
require "support/v1_database"

class V1ImportTaskTest < ActiveSupport::TestCase
  include V1Database::Connected

  KEYS = %w[V1_DATABASE_URL WRITE V1_TEST_ACCOUNTS].freeze

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("v1:import")
    Rake::Task["v1:import"].reenable
    @saved = KEYS.to_h { [ _1, ENV[_1] ] }
  end

  teardown { @saved.each { |key, value| ENV[key] = value } }

  def run_task(**env)
    KEYS.each { ENV[_1] = nil }
    env.each { |key, value| ENV[key.to_s] = value }
    capture_io { Rake::Task["v1:import"].invoke }.first
  end

  test "it needs the address of the copy of v1" do
    error = assert_raises(SystemExit) { run_task }
    assert_match "V1_DATABASE_URL", error.message
  end

  test "without WRITE=1 it is a dry run: it prints the counts and writes nothing" do
    users = User.count

    output = run_task(V1_DATABASE_URL: V1Database.url)

    assert_match "dry run. Nothing was written", output
    assert_match "users: 20 in v1, 9 would be written to v2, 1 joined to a row v2 already has, 10 left out", output
    assert_match "left out, closed_in_v1: 1", output
    assert_equal users, User.count
    assert_not V1Import.exists?
  end

  test "with WRITE=1 it writes, leaves out the made-up accounts it is told of, and refuses a second run" do
    output = run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1", V1_TEST_ACCOUNTS: " Tom@OldApp.example ,")

    assert_match "users: 20 in v1, 8 written to v2, 1 joined to a row v2 already has, 11 left out", output
    assert_match "left out, test_account: 2", output
    assert moved(:lisa)

    Rake::Task["v1:import"].reenable
    error = assert_raises(SystemExit) { run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1") }
    assert_match "already holds an import", error.message
  end
end
