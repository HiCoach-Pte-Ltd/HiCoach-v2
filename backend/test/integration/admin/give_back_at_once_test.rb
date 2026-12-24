require "test_helper"
require "support/at_once"
require_relative "admin_test_helper"

# Staff give Ann's lesson back (Disagreements::Decide) and the press comes twice: the connection was lost and it is
# pressed again, or a second staff member decides at the same moment. She gets it back once, Mia's wallet moves once,
# and whoever comes second reads who decided and what. An hour with Mia on Thu 7 Jan, 10:00 am, S$80.
class AdminGiveBackAtOnceTest < ActionDispatch::IntegrationTest
  include AdminTestHelper
  include AtOnce

  # How the hour was paid: its credit in minutes, what goes back to the card, what comes off Mia's wallet, and what
  # the page says of it. The credit comes back as credit.
  PAID = {
    "by card" => { credit: 0, card: 8000, wallet: 8000, says: "S$80 to the card (not with Airwallex yet)" },
    "half with credit" => { credit: 30, card: 4000, wallet: 4000, says: "S$40 to the card (not with Airwallex yet), 30 min of credit" },
    "with credit" => { credit: 60, card: 0, wallet: 0, says: "1 h of credit" },
    "to Mia by HiCoach, as Ann's card was declined" => { credit: 0, card: 0, wallet: 7612, says: "no longer owed", covered: true }
  }.freeze

  setup do
    @sam, @kim = %w[sam kim].map do |name|
      open_session.tap { |tab| tab.extend(AdminTestHelper).sign_in_approver("#{name}@hicoach.app", name: "#{name.capitalize} Staff") }
    end
  end

  def teach(credit:, covered: false, **)
    CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, minutes: credit, source: "package", added_at: now, expires_on: Date.new(2027, 12, 1)) if credit.positive?
    ask(@ann, "2027-01-07 10:00")
    accept(@ann, "2027-01-07 10:00")
    CardHoldsJob.perform_now
    if covered
      @bank.intent_becomes(anns.card_payments.sole.intent_id, "CANCELLED")
      @bank.declines << ann.airwallex_customer_id
    end
    travel_to t("2027-01-07 11:01")
    CardChargesJob.perform_now
    Payments::Unpaid.cover(anns.unpaid_charge, by: staff, now: now) if covered
    travel_to t("2027-01-07 12:00")
    @disagreement = Disagreements::Write.new(anns, user: ann, side: "student", text: "It was half an hour.", now: now).call
    travel_to t("2027-01-07 15:00")
    @earned = earned
  end

  def earned = CoachEarning.where(coach_profile: @mia).sum(:amount_cents)
  def credit_left = Credits.balance(payer_id: @ann.id, coach_profile_id: @mia.id, sport_id: @tennis.id, now: now).minutes
  def press(tab) = tab.post("/admin/disagreements/#{@disagreement.id}/decide", params: { choice: "refunded-60", decision: "The photos show it." })

  # The first reads that it is decided, the second by whom and what.
  def assert_told(first, second, by:, says:)
    assert_equal [ 302, 422 ], [ first, second ].map { _1.response.status }
    assert_equal "Decided: it goes back to the student. Both sides are told.", first.flash[:notice]
    assert_equal "Already decided by #{by} on Thu 7 Jan 2027, 3:00 pm. Gave back 1 h: #{says}.", second.css_select(".admin-flash-error").last.text.squish
  end

  # Once the decision's own job and the timer's have both sent what is to go to the card, at the same moment.
  def assert_given_back_once(paid)
    @answers = Queue.new
    answers(*Array.new(2) { side { CardRefundsJob.perform_now } })
    assert_equal [ paid[:card] ].reject(&:zero?), @bank.refunds.values.map { _1[:amount_cents] }
    assert_equal [ paid[:credit], paid[:wallet] ], [ credit_left, @earned - earned ]
    assert_equal({ @ann.id => 1, @mia.user_id => 1 }, Notification.where(kind: "lesson_disagreement_decided").group(:user_id).count)
  end

  PAID.each do |how, paid|
    test "two staff give back a lesson paid #{how} at the same moment" do
      teach(**paid)
      go = gate
      blocker = hold_lock_of(@mia, go)
      presses = [ @sam, @kim ].each_with_index.map do |tab, i|
        on_its_own_connection { press(tab) }.tap { wait_until("it waits for the lock") { waiting_for_a_coach == i + 1 } }
      end
      go << true
      assert_equal [ :done ] * 3, [ blocker, *presses ].map(&:value)
      assert_told(@sam, @kim, by: "Sam Staff", says: paid[:says])
      assert_given_back_once(paid)
    end
  end

  # Kim's press is still waiting for Airwallex when Sam's goes through.
  { "answers" => false, "never answers" => true }.each do |what, down|
    test "decided by Sam while Kim's press waits for Airwallex, which then #{what}" do
      teach(**PAID["by card"])
      arrived, go = Queue.new, gate
      @bank.singleton_class.define_method(:refunds_of) do |*args|
        if Thread.current[:held_up]
          Thread.current[:held_up] = false
          arrived << true
          go.pop
          raise Payments::Unavailable, "down" if down
        end
        super(*args)
      end
      kims = on_its_own_connection do
        Thread.current[:held_up] = true
        press(@kim)
      end
      assert arrived.pop(timeout: 5), "Airwallex was never asked"
      press(@sam)
      go << true
      assert_equal :done, kims.value
      assert_told(@sam, @kim, by: "Sam Staff", says: PAID["by card"][:says])
      assert_given_back_once(PAID["by card"])
    end
  end
end
