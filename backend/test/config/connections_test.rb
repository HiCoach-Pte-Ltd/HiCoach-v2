require "test_helper"

# How many connections the servers may open to the database (config/database.yml), whose limit on the live site is 200.
class ConnectionsTest < ActiveSupport::TestCase
  LIVE_LIMIT = 200
  # Three for its owner and a few for Google's own checks.
  KEPT_BACK = 10
  # The most the release lets Google start.
  WEB_SERVERS = Rails.root.join("../docs/deploy/live-workflow.yml").read[/--max-instances (\d+)/, 1].to_i
  # The jobs worker is several processes. Tried with 10 jobs running and the timed ones starting, 23 Dec 2026.
  WORKERS_QUEUE_CONNECTIONS = 16

  test "a release at the busiest time, old servers beside the new, fits in the live database" do
    web = pools.values.sum
    worker = pools("JOBS_WORKER" => "1").except("primary", "queue").values.sum + jobs + WORKERS_QUEUE_CONNECTIONS
    assert_operator 2 * (WEB_SERVERS * web + worker), :<=, LIVE_LIMIT - KEPT_BACK
  end

  test "the servers made ready for the opening are no more than the release allows, and the way back is beside them" do
    lines = Rails.root.join("../docs/deploy/live.md").read.scan(/^gcloud run services update hicoach-live-web .* --min (\w+)$/).flatten
    assert_equal %w[3 default], lines
    assert_includes 1..WEB_SERVERS, lines.first.to_i
  end

  test "every job that runs at the same time can have a connection, and the queue two of its own" do
    [ { "JOBS_WORKER" => "1" }, { "SOLID_QUEUE_IN_PUMA" => "1" } ].each do |env|
      assert_operator pools(env)["primary"], :>=, jobs(env), env.inspect
      assert_operator pools(env)["queue"], :>=, jobs(env) + 2, env.inspect
    end
  end

  test "the jobs worker says it is one before the app starts" do
    assert_match(/ENV\["JOBS_WORKER"\].*config\/environment/m, Rails.root.join("bin/jobs").read)
  end

  private

  def pools(env = {}) = settings("database", env).transform_values { _1["max_connections"] }

  def jobs(env = {}) = settings("queue", env)["workers"].sum { _1["threads"] }

  def settings(file, env)
    names = %w[SOLID_QUEUE_IN_PUMA JOBS_WORKER RAILS_MAX_THREADS]
    was = ENV.to_h.slice(*names)
    names.each { ENV[_1] = env[_1] }
    ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/#{file}.yml"))["production"]
  ensure
    names.each { ENV[_1] = was[_1] }
  end
end
