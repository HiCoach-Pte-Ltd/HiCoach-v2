require "test_helper"
require "puma/configuration"

# The test site runs its jobs inside the web server on 1 GB (config/puma.rb).
class PumaConfigTest < ActiveSupport::TestCase
  test "jobs inside the web server run in its own process, not as four more copies of the app" do
    was = ENV["SOLID_QUEUE_IN_PUMA"]
    ENV["SOLID_QUEUE_IN_PUMA"] = "1"
    config = Puma::Configuration.new(config_files: [ Rails.root.join("config/puma.rb").to_s ])
    config.clamp
    assert_equal :async, config.options[:solid_queue_mode]
  ensure
    ENV["SOLID_QUEUE_IN_PUMA"] = was
  end
end
