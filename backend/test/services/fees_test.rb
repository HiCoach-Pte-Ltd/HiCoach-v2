require "test_helper"

class FeesTest < ActiveSupport::TestCase
  test "the fee is 3.4% rounded up to the cent, plus S$1" do
    { 10_000 => 440, 5_000 => 270, 13_000 => 542, 100_000 => 3_500 }.each do |payment, fee|
      assert_equal fee, Fees.fee_cents(payment), "fee on #{payment}"
    end
  end

  test "a payment whose 3.4% has a part cent is rounded up, in HiCoach's favour" do
    # S$97.50: 3.4% is 331.5 cents, so the fee is 332 + 100 and the coach receives S$93.18
    assert_equal 432, Fees.fee_cents(9_750)
    assert_equal 9_318, Fees.coach_receives_cents(9_750)
    # S$2.01: 3.4% is 6.834 cents, rounded up to 7
    assert_equal 107, Fees.fee_cents(201)
  end

  test "the coach receives the payment minus the fee" do
    assert_equal 9_560, Fees.coach_receives_cents(10_000)
    assert_equal 7_628, Fees.coach_receives_cents(8_000)
    assert_equal 11_492, Fees.coach_receives_cents(12_000)
  end

  test "nothing to pay: S$0 charges nothing and costs no fee" do
    assert_equal [ 0, 0, 0 ], rule(0)
  end

  test "a payment under the S$1.04 minimum is raised to it; there the fee is the whole charge" do
    assert_equal [ 104, 104, 0 ], rule(1)
    assert_equal [ 104, 104, 0 ], rule(103)
    assert_equal [ 104, 104, 0 ], rule(104)
    assert_equal [ 105, 104, 1 ], rule(105)
  end

  test "the rule on the S$97.50 example" do
    assert_equal [ 9_750, 432, 9_318 ], rule(9_750)
  end

  test "a negative amount raises" do
    assert_raises(ArgumentError) { Fees.charge_cents(-1) }
    assert_raises(ArgumentError) { Fees.fee_cents(-1) }
    assert_raises(ArgumentError) { Fees.coach_receives_cents(-1) }
  end

  private

  def rule(amount) = [ Fees.charge_cents(amount), Fees.fee_cents(amount), Fees.coach_receives_cents(amount) ]
end
