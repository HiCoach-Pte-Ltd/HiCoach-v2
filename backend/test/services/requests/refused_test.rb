require "test_helper"

class RequestsRefusedTest < ActiveSupport::TestCase
  test "carries a code and a message" do
    e = Requests::Refused.new("time_taken", "This time is taken.")
    assert_kind_of StandardError, e
    assert_equal "time_taken", e.code
    assert_equal "This time is taken.", e.message
  end

  test "a refusal is a 409, except an invalid input, which is a 422" do
    assert_equal 409, Requests::Refused.new("held_by_series", "x").http_status
    %w[slot_not_offered invalid_reason invalid_scope invalid_amount invalid_date].each do |code|
      assert_equal 422, Requests::Refused.new(code, "x").http_status, code
    end
  end
end
