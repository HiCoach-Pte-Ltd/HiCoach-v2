require "test_helper"
require "support/at_once"

# A line for the Month page (MoneyMove) is written inside the charge it is about. It mustn't stop the charge, and nothing
# may be saved without the charge either.
class MoneyMoveAtOnceTest < ActiveSupport::TestCase
  include AtOnce

  def taught
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    travel_to t("2027-01-07 09:00")
    CardHoldsJob.perform_now
    travel_to t("2027-01-07 11:01")
  end

  # The next thing asked of the connection finds it gone: with the line written, that is the release of its savepoint.
  def hang_up
    pid = MoneyMove.connection.select_value("SELECT pg_backend_pid()")
    on_its_own_connection { User.connection.execute("SELECT pg_terminate_backend(#{pid})") }.join
    wait_until_gone(pid)
  end

  def wait_until_gone(pid)
    on_its_own_connection { wait_until("it is hung up") { User.connection.select_value("SELECT count(*) FROM pg_stat_activity WHERE pid = #{pid}").zero? } }.join
  end

  def saved = [ CardPayment.sole.status, CoachEarning.count, MoneyMove.where(kind: "taken").count ]

  test "the connection is lost as a charge's line is written: nothing of the charge is saved, and its next run saves it once" do
    taught
    took = MoneyMove.method(:took)
    { "before it" => %i[cut write], "after it" => %i[write cut] }.each do |what, steps|
      MoneyMove.stub(:took, ->(*args) { steps.each { _1 == :cut ? hang_up : took.call(*args) } }) do
        assert_error_reported(ActiveRecord::ConnectionFailed) { CardChargesJob.perform_now }
      end
      assert_equal [ "held", 0, 0 ], saved, what
      travel 5.minutes
    end

    CardChargesJob.perform_now
    assert_equal [ "charged", 1, 1 ], saved
    assert_equal 1, @bank.captured.size
    assert_empty wrong_money
    assert_empty MoneyMove.missing
  end

  test "a save that changes nothing adds no line, as the morning job can be adding it, and money is never taken twice" do
    taught
    CardChargesJob.perform_now
    payment = CardPayment.sole
    MoneyMove.delete_all
    payment.save!
    assert_equal 0, MoneyMove.count

    MoneyMove.add_missing
    assert_equal [ payment.id ], MoneyMove.where(kind: "taken").pluck(:record_id)
    assert_raises(ActiveRecord::RecordNotUnique) { MoneyMove.create!(record_id: payment.id, kind: "taken", cents: 1, moved_at: now) }
  end

  test "a payment's line fails and a part of it is left over: the line that follows is for all of it, not for that part" do
    taught
    CardChargesJob.perform_now
    payment = CardPayment.sole
    MoneyMove.delete_all
    LeftOverPayment.record(payment, 1000, LeftOverPayment::OTHER_PLACE)
    assert_equal [ [ payment.id, payment.charged_cents ] ], MoneyMove.pluck(:record_id, :cents)
    assert_empty MoneyMove.missing
  end
end
