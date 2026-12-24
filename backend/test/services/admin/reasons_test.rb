require "test_helper"

module Admin
  class ReasonsTest < ActiveSupport::TestCase
    test "every reason a lesson or class can be cancelled for, and every way a lesson is made, has words" do
      assert_empty (Cancellation::REASONS + GroupClass::CANCEL_REASONS).uniq - Reasons::CANCELLED.keys
      assert_empty Lesson::CREATED_VIA - Reasons::MADE.keys
      words = Reasons::CANCELLED.values + Reasons::MADE.values + (Lesson::STATUSES + GroupClass::STATUSES).map { Reasons.state(Lesson.new(status: _1)) }
      assert_empty words.grep(/_/)
    end

    test "a cancellation's detail reads as on the cancel sheet" do
      assert_equal "at the student's request: Feeling unwell", Reasons.cancelled("student", "unwell")
      assert_equal "by the coach: Sick", Reasons.cancelled("coach", "unwell")
      assert_equal "for weather", Reasons.cancelled("weather")
    end

    test "an unpaid charge says why, with Airwallex's word for a card it declined" do
      {
        "issuer_declined" => "the card was declined, Airwallex says: issuer declined", "declined" => "the card was declined",
        "needs_approval" => "the bank wanted the payer to approve the payment", UnpaidCharge::NO_CARD => "there was no card to charge",
        UnpaidCharge::PACKAGE_DISPUTED => "the bank took back the payment for the package",
        SwitchedOff::REASON => "not charged while the account was switched off"
      }.each { |reason, words| assert_equal words, Reasons.unpaid(UnpaidCharge.new(reason: reason)) }
    end
  end
end
