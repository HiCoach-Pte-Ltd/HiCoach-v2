require "test_helper"

class CableConfigTest < ActiveSupport::TestCase
  # Solid Cable stops listening for good once it runs out of tries, and says so nowhere.
  test "open chats wait out a day without the database" do
    waits = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/cable.yml")).dig("production", "reconnect_attempts")
    assert_operator waits.sum, :>=, 1.day
    assert_operator waits.min, :>=, 1, "a wait of 0 would keep the processor busy"
  end
end
