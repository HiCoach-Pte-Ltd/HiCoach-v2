require 'test_helper'

class FaultOnPurposeTest < ActiveSupport::TestCase
  test "this must turn the check red" do
    assert_equal 1, 2
  end
end
