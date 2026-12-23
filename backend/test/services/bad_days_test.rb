require "test_helper"
require "support/bad_week"

# The bad days that would cost the most, acted out from start to finish in one week of lessons, a class, a package and
# payouts (BadWeek): nobody is charged twice, no money is lost or never taken, and nobody is told the same thing twice.
# test/slow/bad_days.rb has the other 126, run by hand. Each takes some seconds.
class BadDaysTest < ActiveSupport::TestCase
  include BadWeek

  test "Airwallex down for 26 hours over a hold falling due, a late cancellation and a package renewing" do
    run_week { |clock| @bank.down = clock >= t("2027-01-06 09:00") && clock < t("2027-01-07 11:00") }
    assert_empty wrong_books
  end

  test "Airwallex down for 26 hours over Sunday's payouts" do
    run_week { |clock| @bank.down = clock >= t("2027-01-10 10:20") && clock < t("2027-01-11 12:20") }
    assert_empty wrong_books
  end

  test "the jobs stopped for 3 hours over a lesson's end" do
    run_week(jobs_off: [ "2027-01-07 10:30", "2027-01-07 13:30" ])
    assert_empty wrong_books
  end

  # In the other three no message ever arrives.
  test "Airwallex's messages all come twice, in the wrong order, and again days later" do
    Payments::Webhook.stub(:secret, "whsec") { run_week { every_message } }
    assert_empty wrong_books + @errors.all
  end
end
