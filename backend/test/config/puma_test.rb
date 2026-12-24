require "test_helper"
require "puma/configuration"

class PumaConfigTest < ActiveSupport::TestCase
  # The test site runs its jobs inside the web server on 1 GB (config/puma.rb).
  test "jobs inside the web server run in its own process, not as four more copies of the app" do
    assert_equal :async, options("SOLID_QUEUE_IN_PUMA" => "1")[:solid_queue_mode]
  end

  test "a request of more than 2 MB is refused before the app reads it" do
    [ {}, { "SOLID_QUEUE_IN_PUMA" => "1" } ].each { |env| assert_equal 2.megabytes, options(env)[:http_content_length_limit] }
  end

  test "every thread that answers people can have a database connection" do
    [ {}, { "SOLID_QUEUE_IN_PUMA" => "1" }, { "RAILS_MAX_THREADS" => "20" } ].each do |env|
      assert_operator connections(env), :>=, options(env)[:max_threads], env.inspect
    end
  end

  private

  def options(env)
    with(env) do
      config = Puma::Configuration.new(config_files: [ Rails.root.join("config/puma.rb").to_s ])
      config.clamp
      config.options
    end
  end

  def connections(env)
    with(env) { ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/database.yml")).dig("production", "primary", "max_connections") }
  end

  def with(env)
    names = %w[SOLID_QUEUE_IN_PUMA RAILS_MAX_THREADS]
    was = ENV.to_h.slice(*names)
    names.each { ENV[_1] = env[_1] }
    yield
  ensure
    names.each { ENV[_1] = was[_1] }
  end
end
