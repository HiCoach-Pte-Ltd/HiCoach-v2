require "test_helper"

class ExampleMatchingTest < ActiveSupport::TestCase
  include ExampleMatching

  def mismatches(example, actual) = example_mismatches(example, actual, "$")

  test "same keys and kinds of values match, whatever the values" do
    assert_empty mismatches({ "a" => 1, "b" => "x", "c" => true }, { "a" => 9, "b" => "y", "c" => false })
  end

  test "missing and extra keys are reported" do
    assert_equal 2, mismatches({ "a" => 1 }, { "b" => 1 }).size
  end

  test "a different kind of value is reported" do
    assert_not_empty mismatches({ "a" => 1 }, { "a" => "1" })
    assert_not_empty mismatches({ "a" => "x" }, { "a" => nil })
  end

  test "null in the example matches any value" do
    assert_empty mismatches({ "a" => nil }, { "a" => { "b" => 1 } })
    assert_empty mismatches({ "a" => nil }, { "a" => nil })
  end

  test "array elements must each match one example element; an empty example matches any array" do
    example = { "l" => [ { "n" => nil }, { "n" => "x" } ] }
    assert_empty mismatches(example, { "l" => [ { "n" => "y" }, { "n" => nil } ] })
    assert_not_empty mismatches(example, { "l" => [ { "z" => 1 } ] })
    assert_empty mismatches(example, { "l" => [] })
    assert_empty mismatches({ "l" => [] }, { "l" => [ 1, 2 ] })
  end
end
