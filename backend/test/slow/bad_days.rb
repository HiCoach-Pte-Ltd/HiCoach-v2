require "test_helper"
require "support/bad_week"

# One week of everything that moves money (BadWeek), with something going wrong in it: the server or the jobs worker
# killed just before or just after each thing it asks of Airwallex, the answer to each lost, Airwallex down for an
# hour and for 26 hours, and the jobs stopped for 3 hours. At the end all of it has happened, once, and every sum is
# right.
#
# It takes about 25 minutes, so its name doesn't end in _test and the normal run leaves it out. Run it by hand:
#
#   bin/rails test test/slow/bad_days.rb
#
# test/services/bad_days_test.rb runs four of these stories in the normal suite, and one of LostJobs.
#
#   TELL=1 bin/rails test test/slow/bad_days.rb -n "/down for 26 hours from 2027-01-06 09:00/"   # prints what each person is told
class BadDays < ActiveSupport::TestCase
  include BadWeek

  CALLS = 33

  test "nothing goes wrong, and Airwallex is asked for something #{CALLS} times" do
    run_week
    assert_equal CALLS, @bank.calls.size
    assert_empty wrong_books + @errors.all
  end

  (1..CALLS).each do |call|
    %i[killed_before killed_after lost].each do |kind|
      test "call #{call}: #{kind}" do
        @bank.fault = [ call, kind ]
        run_week
        assert_empty wrong_books, "#{@bank.calls[call - 1]} #{kind}"
      end
    end
  end

  { "2027-01-05 09:20" => "the declined booking", "2027-01-06 09:00" => "a hold falls due, late and free cancellations, the renewal", "2027-01-06 11:20" => "the renewal", "2027-01-07 10:30" => "a lesson ends",
    "2027-01-08 09:20" => "the refund", "2027-01-08 18:30" => "the class ends", "2027-01-09 11:30" => "a lesson ends", "2027-01-10 10:20" => "the payouts", "2027-01-10 10:31" => "just after them", "2027-01-11 11:00" => "a lesson" }.each do |from, what|
    { "an hour" => 1.hour, "26 hours" => 26.hours }.each do |long, time|
      test "Airwallex down for #{long} from #{from} (#{what})" do
        run_week { |clock| @bank.down = clock >= t(from) && clock < t(from) + time }
        assert_empty wrong_books
      end
    end
    test "the jobs stopped for 3 hours from #{from} (#{what})" do
      run_week(jobs_off: [ from, (t(from) + 3.hours).strftime("%F %R") ])
      assert_empty wrong_books
    end
  end
end
