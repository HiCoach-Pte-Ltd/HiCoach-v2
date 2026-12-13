require "test_helper"

class NotifyTest < ActiveSupport::TestCase
  test "records an in-app notification that has not been sent" do
    n = Notify.record(user: users(:priya), kind: "time_taken", lesson: lessons(:priya_request))
    assert n.persisted?
    assert_equal "in_app", n.channel
    assert_nil n.sent_at
    assert_nil n.read_at
    assert_equal lessons(:priya_request), n.lesson
  end

  test "an unknown kind is refused" do
    assert_raises(ActiveRecord::RecordInvalid) { Notify.record(user: users(:priya), kind: "hello") }
  end

  test "carries the series, the holiday and its data" do
    n = Notify.record(user: users(:lisa), kind: "coach_holiday", series: recurring_series(:chloe_saturdays),
                      holiday: coach_holidays(:daniel_christmas), data: { starts_on: "2026-12-24", skipped_dates: [ "2026-12-26" ] })
    n.reload
    assert_equal recurring_series(:chloe_saturdays), n.recurring_series
    assert_equal coach_holidays(:daniel_christmas), n.coach_holiday
    assert_equal({ "starts_on" => "2026-12-24", "skipped_dates" => [ "2026-12-26" ] }, n.data)
  end

  test "keeps the side the notice is for" do
    assert_equal "student", Notify.record(user: users(:priya), kind: "time_taken", lesson: lessons(:priya_request)).reload.side
  end

  test "a side that can't be worked out leaves it empty and still records the notice" do
    broken = Object.new
    def broken.side = raise("broken words")
    def broken.message = nil
    Push::Words.stub(:new, broken) do
      n = Notify.record(user: users(:priya), kind: "time_taken", lesson: lessons(:priya_request))
      assert n.reload.persisted?
      assert_nil n.side
    end
  end
end
