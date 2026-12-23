require "test_helper"
require "support/at_once"

# What was undone is never taken for saved (config/initializers/lost_transaction.rb), whoever rescued the error: a
# notice's side and its email are each worked out inside the charge or cancellation, and mustn't stop it.
class LostTransactionTest < ActiveSupport::TestCase
  include AtOnce

  # What is asked of the database there goes wrong, once.
  def failing(target, name, sql)
    real, failed = target.method(name), false
    target.stub(name, lambda { |*args, **options|
      unless failed
        failed = true
        ActiveRecord::Base.connection.execute(sql)
      end
      real.call(*args, **options)
    }) { yield }
  ensure
    assert failed, "it was never asked"
  end

  def class_over
    group_class = group_class("2027-01-07 10:00", weekly: false)
    join(group_class, @ann, @ben)
    travel_to t("2027-01-07 11:00")
    @bank.intent_becomes(GroupClassPlace.find_by!(payer: @ann).card_payments.sole.intent_id, "CANCELLED")
    @bank.declines << @ann.airwallex_customer_id
    group_class
  end

  TOO_SLOW = "SELECT 1/0".freeze # An error, as a question that took over 30 seconds is.
  HUNG_UP = "SELECT pg_terminate_backend(pg_backend_pid())".freeze

  { "the notice's side is worked out" => [ Push::Words, :new ], "its email is about to be queued" => [ Emails, :can_reach? ] }.each do |what, at|
    { "a question fails" => TOO_SLOW, "the connection is lost" => HUNG_UP }.each do |fault, sql|
      test "#{fault} as #{what}, while what Ann owes for her class is saved: the job says so, and its next run saves it" do
        group_class = class_over
        assert_raises(ActiveRecord::StatementInvalid, ActiveRecord::ConnectionNotEstablished) { failing(*at, sql) { ClassPaymentsJob.perform_now } }
        assert_equal [ 0, nil ], [ UnpaidCharge.count, group_class.reload.settled_at ]

        ClassPaymentsJob.perform_now
        assert_equal [ @ann.id ], UnpaidCharge.owing.pluck(:payer_id)
        assert_equal 1, Notification.where(user: @ann, kind: "class_unpaid").count
        assert group_class.reload.settled_at
      end
    end
  end

  test "what follows a commit isn't done when nothing was saved, and the connection goes on" do
    followed = false
    error = assert_raises(ActiveRecord::TransactionRollbackError) do
      User.transaction do
        ann.update!(name: "Anna")
        ActiveRecord.after_all_transactions_commit { followed = true }
        User.connection.execute(TOO_SLOW) rescue nil
      end
    end
    assert_match "nothing was saved", error.message
    assert_equal [ false, @ann.name ], [ followed, ann.name ]
    User.transaction { ann.update!(name: "Anna") }
    assert_equal "Anna", ann.name
  end

  test "an error undone on a savepoint of its own loses nothing else" do
    User.transaction do
      ann.update!(name: "Anna")
      User.transaction(requires_new: true) { User.connection.execute(TOO_SLOW) } rescue nil
    end
    assert_equal "Anna", ann.name
  end
end
