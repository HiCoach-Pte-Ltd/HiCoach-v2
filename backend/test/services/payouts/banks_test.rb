require "test_helper"

class PayoutsBanksTest < ActiveSupport::TestCase
  test "every bank has its own code and a Singapore bank code, and Airwallex takes its account numbers" do
    banks = Payouts::Banks::ALL
    assert_equal banks.size, banks.map(&:code).uniq.size
    assert_equal banks.size, banks.map(&:swift).uniq.size
    banks.each do |bank|
      assert_match(/\A[A-Z]{4}SG[A-Z0-9]{2}\z/, bank.swift, bank.name)
      # Airwallex takes account numbers of 7 to 17 characters.
      assert(bank.digits.all? { (7..17).cover?(_1) }, bank.name)
    end
    assert_equal "MariBank", Payouts::Banks.find("maribank").name
    assert_nil Payouts::Banks.find("no_such_bank")
    assert_nil Payouts::Banks.find(nil)
  end
end
