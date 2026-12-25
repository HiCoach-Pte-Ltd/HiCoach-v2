require "test_helper"
require "support/own_connections"

# Two tries at one package link in flight at once on hicoach.app (Pay clicked twice, or the page open in two tabs):
# each request has its own database connection, as for real, so this test runs outside a transaction and clears up
# after itself. Sat 12 Dec 2026, 8:45 am. Daniel sent Wei Ling his 10 hours of tennis for S$955.
class WebPackageLinkBuyLocksTest < ActionDispatch::IntegrationTest
  include OwnConnections

  self.use_transactional_tests = false

  def coach = coach_profiles(:daniel)
  def path = "/p/#{@link.display_code}"

  setup do
    travel_to t("2026-12-12 08:45")
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [], whatsapp_number: "+6591239998")
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: @user)
    give_card(@user)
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
    PaymentCard.where(user_id: @user.id).delete_all
    SecurityEvent.where(user_id: @user.id).delete_all
    @user.delete
  end

  # A browser tab signed in as Wei Ling.
  def tab
    open_session.tap { _1.post "/auth/password", params: { email: @user.email, password: "correct-horse", return_to: path } }
  end

  # The bank keeps whoever asks it for a hold waiting until `go`. Returns the queue that says someone is there.
  def bank_waits(fake, go)
    in_bank = Queue.new
    ask = fake.method(:confirm_hold)
    fake.define_singleton_method(:confirm_hold) do |*args, **more|
      in_bank << true
      go.pop
      ask.call(*args, **more)
    end
    in_bank
  end

  # The second try has stopped: at the link's lock, or (were there no lock) at the bank as well.
  def second_try_stopped(in_bank)
    wait_until("the second try waits for the link") { waiting_for_a_coach == 1 || in_bank.size == 1 }
  end

  def assert_bought_once(fake)
    purchase = PackagePurchase.where(package_link_id: @link.id, status: "paid").sole
    assert_equal [ [ purchase.intent_id, 95_500 ] ], fake.captured
    assert_empty fake.held, "a hold was left on the card"
    assert_equal 600, CreditBatch.where(payer_id: @user.id).sole.minutes
    assert_equal 1, Notification.where(user_id: coach.user_id, kind: "package_bought").count
    # Each try let the link go: the connections, back in the pool, hold no lock.
    assert_equal 0, advisory_locks
  end

  test "Pay clicked twice at the same moment buys the package once, takes the price once and leaves no hold" do
    tabs = [ tab, tab ]
    with_payments do |fake|
      go = gate
      in_bank = bank_waits(fake, go)
      pages = Queue.new
      clicks = tabs.map do |session|
        on_its_own_connection do
          session.post "#{path}/buy", params: { auto_renew: "1" }
          session.follow_redirect!
          pages << [ session.response.body.include?("Your package is bought"), session.response.body.include?(%(class="web-error)) ]
        end
      end
      assert in_bank.pop(timeout: 5), "the first click never reached the bank"
      second_try_stopped(in_bank)
      2.times { go << true }

      assert clicks.all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done, :done ], clicks.map(&:value)
      assert_bought_once(fake)
      assert_equal 1, PackagePurchase.where(package_link_id: @link.id).count
      # Both tabs land on the bought page, neither with an error.
      assert_equal [ [ true, false ], [ true, false ] ], Array.new(2) { pages.pop }
    end
  end

  test "the bank's form opened in another tab while Pay is going through waits, then is told the package is bought" do
    tabs = [ tab, tab ]
    with_payments do |fake|
      go = gate
      in_bank = bank_waits(fake, go)
      click = on_its_own_connection { tabs.first.post "#{path}/buy", params: { auto_renew: "1" } }
      assert in_bank.pop(timeout: 5), "the click never reached the bank"
      form = on_its_own_connection { tabs.last.post "#{path}/setup", params: { auto_renew: "1" }, as: :json }
      wait_until("the form waits for the link") { waiting_for_a_coach == 1 || form.join(0) }
      go << true

      assert [ click, form ].all? { _1.join(15) }, "something is still waiting for a lock"
      # Nothing for the bank to approve: the page opens again as bought.
      assert_equal [ 200, { "done" => true } ], [ tabs.last.response.status, tabs.last.response.parsed_body ]
      assert_bought_once(fake)
    end
  end

  # The fault this guards against: the second tab marked the first try "replaced" from a copy it had read before
  # Airwallex's message took the money, and then charged the card again.
  test "Airwallex's message is taking the approved payment as Pay is pressed in another tab: the press waits, and the price is taken once" do
    tabs = [ tab, tab ]
    with_payments do |fake|
      tabs.first.post "#{path}/setup", params: { auto_renew: "1" }, as: :json
      intent_id = tabs.first.response.parsed_body.fetch("intent_id")
      fake.approve(intent_id)
      # Airwallex keeps whoever asks it to take the money waiting until `go`, under the coach's lock.
      go = gate
      taking = Queue.new
      take = fake.method(:capture)
      fake.define_singleton_method(:capture) do |*args|
        taking << true
        go.pop
        take.call(*args)
      end
      message = on_its_own_connection { Packages::Buy.settle(PackagePurchase.find_by!(intent_id: intent_id), now: Time.current) }
      assert taking.pop(timeout: 5), "the message never got as far as taking the money"
      click = on_its_own_connection do
        tabs.last.post "#{path}/buy", params: { auto_renew: "1" }
        tabs.last.follow_redirect!
      end
      wait_until("the press waits for the coach") { waiting_for_a_coach == 1 }
      2.times { go << true }

      assert [ message, click ].all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done, :done ], [ message.value, click.value ]
      assert_bought_once(fake)
      assert_equal [ [ "paid", intent_id ] ], PackagePurchase.where(package_link_id: @link.id).pluck(:status, :intent_id)
      assert_empty fake.released
      assert_includes tabs.last.response.body, "Your package is bought"
      assert_not_includes tabs.last.response.body, %(class="web-error)
    end
  end
end
