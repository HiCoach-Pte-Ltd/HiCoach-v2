require "test_helper"

# Staff hear of a helper that is out of reach once, not for every email or phone (Outage).
class OutageTest < ActiveSupport::TestCase
  def failed(**) = capture_error_reports(Timeout::Error) { Outage.failed("email", Timeout::Error.new("down"), what_it_means: "No email", **) }.size

  test "told once, again the next day, and at once when it answered in between" do
    travel_to t("2026-12-14 07:00")
    assert_equal 1, failed
    travel 6.hours
    assert_equal 0, failed
    travel_to t("2026-12-15 07:00")
    assert_equal 1, failed

    Outage.over("email")
    assert_equal 1, failed
  end

  test "a short fault tells nobody" do
    travel_to t("2026-12-14 07:00")
    assert_equal 0, failed(after: 15.minutes)
    travel 10.minutes
    Outage.over("email")
    travel 10.minutes
    assert_equal 0, failed(after: 15.minutes)
    travel 15.minutes
    assert_equal 1, failed(after: 15.minutes)
  end

  test "two short faults a day apart, with nothing asked in between, tell nobody" do
    travel_to t("2026-12-14 07:00")
    assert_equal 0, failed(after: 15.minutes)
    travel 1.day
    assert_equal 0, failed(after: 15.minutes)
  end
end
