require "test_helper"

class QueueConfigTest < ActiveSupport::TestCase
  # Solid Queue's worker needs a connection for each job it runs, and two of its own.
  test "every job that runs at the same time can have a database connection" do
    [ nil, "1" ].each do |in_puma|
      was = ENV["SOLID_QUEUE_IN_PUMA"]
      ENV["SOLID_QUEUE_IN_PUMA"] = in_puma
      jobs = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/queue.yml")).dig("production", "workers").sum { _1["threads"] }
      connections = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/database.yml")).dig("production", "queue", "max_connections")
      assert_operator connections, :>=, jobs + 2, "SOLID_QUEUE_IN_PUMA=#{in_puma.inspect}"
    ensure
      ENV["SOLID_QUEUE_IN_PUMA"] = was
    end
  end
end
