require "test_helper"

class FeesTest < ActiveSupport::TestCase
  test "the fee is 3.4% rounded down to the cent, plus S$1" do
    { 10_000 => 440, 5_000 => 270, 13_000 => 542, 100_000 => 3_500 }.each do |payment, fee|
      assert_equal fee, Fees.fee_cents(payment), "fee on #{payment}"
    end
  end

  test "a payment whose 3.4% has a half cent is rounded down, in the coach's favour" do
    # S$97.50: 3.4% is 331.5 cents, so the fee is 331 + 100 and the coach receives S$93.19
    assert_equal 431, Fees.fee_cents(9_750)
    assert_equal 9_319, Fees.coach_receives_cents(9_750)
  end

  test "the coach receives the payment minus the fee" do
    assert_equal 9_560, Fees.coach_receives_cents(10_000)
    assert_equal 7_628, Fees.coach_receives_cents(8_000)
    assert_equal 11_492, Fees.coach_receives_cents(12_000)
  end

  test "nothing to pay: S$0 charges nothing and costs no fee" do
    assert_equal [ 0, 0, 0 ], rule(0)
  end

  test "a payment under the S$1.04 minimum is raised to it, and the coach receives 1 cent" do
    assert_equal [ 104, 103, 1 ], rule(1)
    assert_equal [ 104, 103, 1 ], rule(103)
    assert_equal [ 104, 103, 1 ], rule(104)
    assert_equal [ 105, 103, 2 ], rule(105)
  end

  test "the rule on the S$97.50 example" do
    assert_equal [ 9_750, 431, 9_319 ], rule(9_750)
  end

  test "a negative amount raises" do
    assert_raises(ArgumentError) { Fees.charge_cents(-1) }
    assert_raises(ArgumentError) { Fees.fee_cents(-1) }
    assert_raises(ArgumentError) { Fees.coach_receives_cents(-1) }
  end

  private

  def rule(amount) = [ Fees.charge_cents(amount), Fees.fee_cents(amount), Fees.coach_receives_cents(amount) ]
end
