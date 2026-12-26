require "test_helper"

class FeesTest < ActiveSupport::TestCase
  test "the fee is 3.6% rounded up to the cent, plus S$1" do
    { 10_000 => 460, 5_000 => 280, 13_000 => 568, 100_000 => 3_700 }.each do |payment, cents|
      assert_equal cents, fee.fee_cents(payment), "fee on #{payment}"
    end
  end

  test "Fees itself answers no sum, so a call written before fees could change fails loudly" do
    Fees::Sums.public_instance_methods.each do |sum|
      assert_not_respond_to Fees, sum
    end
    assert_raises(NoMethodError) { Fees.coach_receives_cents(8_000) }
  end

  test "a payment whose 3.6% has a part cent is rounded up, in HiCoach's favour" do
    # S$87: 3.6% is 313.2 cents, so the fee is 314 + 100 and the coach receives S$82.86
    assert_equal 414, fee.fee_cents(8_700)
    assert_equal 8_286, fee.coach_receives_cents(8_700)
    # S$2.01: 3.6% is 7.236 cents, rounded up to 8
    assert_equal 108, fee.fee_cents(201)
  end

  test "the coach receives the payment minus the fee" do
    assert_equal 9_540, fee.coach_receives_cents(10_000)
    assert_equal 7_612, fee.coach_receives_cents(8_000)
    assert_equal 11_468, fee.coach_receives_cents(12_000)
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

  test "a package's fee is 3.6% rounded up, plus S$0.50, plus S$0.50 for each of its hours" do
    assert_equal [ 4_150, 95_850 ], package_rule(100_000, 10)
    assert_equal [ 3_250, 71_750 ], package_rule(75_000, 10)
    # S$955: 3.6% is 3438 cents exactly; S$955.01 has a part cent, rounded up
    assert_equal [ 3_988, 91_512 ], package_rule(95_500, 10)
    assert_equal 3_439 + 550, fee.package_fee_cents(95_501, 10)
    assert_equal [ 870, 19_130 ], package_rule(20_000, 2)
  end

  test "a month of a weekly class: part of an hour costs that part of S$0.50, rounded up to the cent" do
    # S$100 for 50 minutes: 3.6% is S$3.60, plus S$0.50, plus 41.67 cents.
    assert_equal [ 452, 9_548 ], [ fee.monthly_fee_cents(10_000, 50), fee.monthly_coach_receives_cents(10_000, 50) ]
    assert_equal 460, fee.monthly_fee_cents(10_000, 60)
  end

  test "a package nothing was paid for has no fee" do
    assert_equal [ 0, 0 ], package_rule(0, 10)
  end

  test "a package's lowest price is the smallest one its fee doesn't pass, so the coach never loses on a sale" do
    { 2 => 156, 5 => 312, 10 => 571, 20 => 1_090, 100 => 5_239 }.each do |hours, lowest|
      assert_equal lowest, fee.package_minimum_cents(hours), "#{hours} hours"
      assert_equal 0, fee.package_coach_receives_cents(lowest, hours)
      assert_operator fee.package_fee_cents(lowest - 1, hours), :>, lowest - 1
    end
  end

  test "the price to charge to receive an amount is the next whole dollar that brings at least that much" do
    { 8_000 => 8_500, 5_000 => 5_300, 10_000 => 10_500, 104 => 300, 7_612 => 8_000, 9_540 => 10_000, 9_541 => 10_100 }.each do |wanted, price|
      assert_equal price, fee.price_to_receive_cents(wanted), "to receive #{wanted}"
      assert_operator fee.coach_receives_cents(price), :>=, wanted
      assert_operator fee.coach_receives_cents(price - 100), :<, wanted
    end
    assert_equal 8_094, fee.coach_receives_cents(8_500)
  end

  test "the same for a whole package" do
    assert_equal 78_400, fee.package_price_to_receive_cents(75_000, 10)
    assert_equal 75_027, fee.package_coach_receives_cents(78_400, 10)
    assert_operator fee.package_coach_receives_cents(78_300, 10), :<, 75_000
    # Exactly what a price brings is asked for: that price, not the next one.
    assert_equal 78_400, fee.package_price_to_receive_cents(75_027, 10)
  end

  test "a negative amount, or hours that aren't a whole number from 1, raises" do
    assert_raises(ArgumentError) { fee.charge_cents(-1) }
    assert_raises(ArgumentError) { fee.fee_cents(-1) }
    assert_raises(ArgumentError) { fee.coach_receives_cents(-1) }
    assert_raises(ArgumentError) { fee.package_fee_cents(-1, 10) }
    assert_raises(ArgumentError) { fee.package_fee_cents(10_000, 0) }
    assert_raises(ArgumentError) { fee.package_minimum_cents(2.5) }
    assert_raises(ArgumentError) { fee.price_to_receive_cents(-1) }
  end

  private

  # The sums of the fee HiCoach started with.
  def fee = Fees.first

  def rule(amount) = [ fee.charge_cents(amount), fee.fee_cents(amount), fee.coach_receives_cents(amount) ]

  def package_rule(price, hours) = [ fee.package_fee_cents(price, hours), fee.package_coach_receives_cents(price, hours) ]
end
