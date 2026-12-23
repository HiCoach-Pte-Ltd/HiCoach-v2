require "test_helper"
require "support/own_connections"
require "support/v1_database"

# Someone saves their own card at the very moment their moved card is written. Each has its own database connection, as
# for real, so this test runs outside a transaction and clears up after itself.
class Import::V1::CardsLocksTest < ActiveSupport::TestCase
  include V1Database::Connected
  include OwnConnections

  self.use_transactional_tests = false

  setup do
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
    @moved = V1Import.create!(v1_table: "users", v1_id: V1Database.id(:lisa), v2_table: "users", v2_id: @user.id, created_at: Time.current)
  end

  teardown do
    finish_threads
    PaymentCard.where(user_id: @user.id).delete_all
    V1Import.where(v2_table: "payment_cards").or(V1Import.where(id: @moved.id)).delete_all
    @user.delete
  end

  test "neither is stopped, and the card they saved stands" do
    list = "Airwallex consent ID,Airwallex customer ID,Airwallex payment method ID,External Card ID,External customer ID,Migration failure reason," \
           "Is verified,Card issuing country\ncst_made0up0one,cus_made0up0one,mtd_made0up0one,pm_lisa,cus_lisa,NULL,TRUE,SG\n"
    has_login = Queue.new
    go = gate
    results = Queue.new

    with_payments do |fake|
      fake.consent_becomes("cst_made0up0one", "VERIFIED", customer_id: "cus_made0up0one")
      # As Payments::SaveCard: the login first, then its card. By plain SQL, because the import's Quiet is on for the whole process.
      own = on_its_own_connection do
        ApplicationRecord.transaction do
          User.lock.find(@user.id)
          has_login << true
          go.pop
          PaymentCard.insert_all!([ { user_id: @user.id, consent_id: "cst_own", last4: "9999", expiry_month: 1, expiry_year: 2031, created_at: Time.current, updated_at: Time.current } ])
        end
      end
      has_login.pop
      import = on_its_own_connection { results << Import::V1::Cards.call(list:, write: true) }
      wait_until("the import waits for the login") { waiting_for_lock.positive? }
      go << true
      assert [ own, import ].all? { _1.join(15) }, "something is still waiting for a lock"
    end

    assert_equal({ "has_a_card_in_v2" => 1 }, results.pop.skipped)
    assert_equal [ "cst_own" ], PaymentCard.where(user_id: @user.id).pluck(:consent_id)
  end

  def waiting_for_lock
    ApplicationRecord.connection.select_value("SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
  end
end
