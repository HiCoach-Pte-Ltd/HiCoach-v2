require "test_helper"
require "support/own_connections"

# Two buys of one package link in flight at once in the app (a double tap, or a retry while the first is still going):
# each request has its own database connection, as for real, so this test runs outside a transaction and clears up
# after itself. Sat 12 Dec 2026, 8:45 am. Daniel sent Wei Ling his 10 hours of tennis for S$955.
class StudentPackageLinkBuyLocksTest < ActionDispatch::IntegrationTest
  include OwnConnections

  self.use_transactional_tests = false

  def coach = coach_profiles(:daniel)

  setup do
    travel_to t("2026-12-12 08:45")
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [], whatsapp_number: "+6591239998")
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: @user)
  end

  teardown do
    finish_threads
    purchases = PackagePurchase.where(package_link_id: @link.id)
    batches = CreditBatch.where(package_purchase_id: purchases.select(:id))
    CreditUse.where(credit_batch_id: batches.select(:id)).delete_all
    batches.delete_all
    CoachEarning.where(package_purchase_id: purchases.select(:id)).delete_all
    purchases.delete_all
    Notification.where(user_id: [ @user.id, coach.user_id ]).delete_all
    @link.delete
    @package.delete
    [ CoachStudent.where(payer: @user), Learner.where(user: @user) ].each(&:delete_all)
    AllowlistedJwt.where(user_id: @user.id).delete_all
    PaymentCard.where(user_id: @user.id).delete_all
    SecurityEvent.where(user_id: @user.id).delete_all
    @user.delete
  end

  test "two buys at the same moment buy the package once and take the price once" do
    give_card(@user)
    post "/api/v1/sessions", params: { email: @user.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    with_payments do |fake|
      # The bank keeps the first buy waiting until the second has reached the link's lock.
      asked = 0
      in_bank = Queue.new
      go = gate
      ask = fake.method(:confirm_hold)
      fake.define_singleton_method(:confirm_hold) do |*args, **more|
        asked += 1
        in_bank << true
        go.pop
        ask.call(*args, **more)
      end
      answers = Queue.new
      taps = Array.new(2) do
        on_its_own_connection do
          session = open_session
          session.post "/api/v1/student/package_links/#{@link.display_code}/buy", headers: headers, as: :json
          answers << [ session.response.status, session.response.parsed_body.dig("package_link", "state") ]
        end
      end
      assert in_bank.pop(timeout: 5), "the first buy never reached the bank"
      wait_until("the second buy waits for the link") { waiting_for_a_coach == 1 }
      go << true

      assert taps.all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done, :done ], taps.map(&:value)
      assert_equal [ [ 200, "bought" ], [ 200, "bought" ] ], Array.new(2) { answers.pop }
      purchase = PackagePurchase.where(package_link_id: @link.id).sole
      assert_equal [ [ purchase.intent_id, 95_500 ] ], fake.captured
      assert_equal [ 1, [] ], [ asked, fake.held ]
      assert_equal 600, CreditBatch.where(payer_id: @user.id).sole.minutes
      # Both let the link go, the second after its refusal too: their connections, back in the pool, hold no lock.
      assert_equal 0, advisory_locks
    end
  end
end
