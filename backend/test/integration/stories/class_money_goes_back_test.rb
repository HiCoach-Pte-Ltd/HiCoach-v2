require "test_helper"
require "support/words_match_money"
require "support/books_agree"
require_relative "../admin/admin_test_helper"

# A bank dispute of Sarah's S$60 for Daniel's class on Wed 16 Dec 2026, and the payout with it in, as MoneyGoesBackStoryTest
# tells them for a lesson. The wallet, Home, Earnings, the statement and staff's pages agree at every step (BooksAgree).
class ClassMoneyGoesBackTest < ActionDispatch::IntegrationTest
  include IdsChecked
  include ActiveJob::TestHelper
  include AdminTestHelper
  include WordsMatchMoney
  include BooksAgree

  PRICE = 6000
  EARNED = 5684
  TAKEN_BACK = "Sarah disputed this payment and the bank took it back."

  setup do
    empty_books
    users(:sarah_koh).update!(password: "correct-horse")
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
  end

  [ false, true ].each do |weekly|
    test "a #{weekly ? 'weekly' : 'one-off'} class: the bank takes the payment back while the payout is on its way, the payout fails, and the dispute is lost" do
      story(weekly: weekly) do
        class_ends
        assert_equal EARNED, books_agree(t("2026-12-16 10:00"))["pending_cents"]
        travel_to(t("2026-12-20 08:00"))
        # Another S$100 of Daniel's own, so that something is left to send again.
        CoachEarning.create!(coach_profile: coach, source: "package_upfront", amount_cents: 10_000, earned_at: Time.current)
        withdrawal = Withdrawal.create!(coach_profile: coach, amount_cents: EARNED + 10_000, status: "requested", requested_at: t("2026-12-19 11:00"), paid_on: Date.new(2026, 12, 20))
        send_payouts
        dispute("2026-12-20 09:30", "REQUIRES_RESPONSE")
        assert_equal(-PRICE, Coach::Wallet.available_cents(coach, Time.current))
        assert_equal "S$60 charged to your card, S$60 taken back by the bank.", student_line
        assert_equal "#{TAKEN_BACK} S$60 is off your wallet, and goes back if the dispute is won.", class_screen

        payout_becomes("FAILED")
        assert_equal [ "failed", EARNED + 10_000 - PRICE, 0 ], [ *withdrawal.reload.values_at(:status, :amount_cents), Coach::Wallet.available_cents(coach, Time.current) ]
        send_payouts
        payout_becomes("PAID")
        dispute("2026-12-23 12:00", "LOST")
        assert_equal [ 15_684, 9_684 ], @airwallex.payouts.values.map { _1[:amount_cents] }
        assert_equal "The dispute of Sarah's payment wasn't won, so the S$60 already off your wallet stays off. It isn't taken again.", notices.last
        assert_equal "#{TAKEN_BACK} S$60 is off your wallet.", class_screen
        assert_equal 0, Coach::Wallet.available_cents(coach, Time.current)
        assert_match "Lost: the student keeps the money", staff_page("disputes")
        assert_match(/Coach's earning in all\s*-S\$3\.16/, staff_page("group_classes/#{@class.id}"))
      end
    end
  end

  test "a declined class that Sarah pays on the page: a dispute inside the 48 hours that is won leaves everyone's figures as they were" do
    story do
      @airwallex.intent_becomes(place.card_payments.sole.intent_id, "CANCELLED")
      @airwallex.decline_with = "insufficient_funds"
      class_ends
      assert_equal [ 0, "Not paid yet" ], [ CoachEarning.where(coach_profile: coach).count, class_screen(:unpaid_line) ]

      @airwallex.decline_with = nil
      travel_to t("2026-12-16 10:00")
      path = "/api/v1/student/payments/class_places/#{place.id}"
      post "#{path}/setup", headers: auth(:sarah_koh), as: :json, params: { shown_cents: PRICE }
      intent = response.parsed_body.dig("session", "intent_id")
      @airwallex.approve(intent)
      post path, headers: auth(:sarah_koh), as: :json, params: { intent_id: intent }
      assert_equal "S$60 paid. Thank you.", response.parsed_body["notice"]
      assert_equal EARNED, books_agree(t("2026-12-16 10:30"))["pending_cents"]

      assert_nil class_screen
      dispute("2026-12-17 07:00", "REQUIRES_RESPONSE", stage: "RFI")
      assert_equal "Sarah's bank is asking about this payment. HiCoach is answering, and nothing has come off your wallet for it.", class_screen
      dispute("2026-12-18 07:00", "REQUIRES_RESPONSE")
      assert_equal [ -PRICE, EARNED ], books_agree(t("2026-12-18 07:10")).values_at("available_cents", "pending_cents")
      dispute("2026-12-28 09:00", "WON")
      assert_equal [ EARNED, 0 ], books_agree(t("2026-12-28 09:10")).values_at("available_cents", "pending_cents")
      assert_equal "Sarah disputed this payment and the bank gave it back. S$60 is back in your wallet.", notices.last
      assert_equal notices.last, class_screen
      assert_equal "S$60 charged to your card.", student_line
      assert_equal PRICE - EARNED, hicoach_keeps(@airwallex)
    end
  end

  test "S$20 of Sarah's S$60 went back by hand before staff give all of it back: what she spent is nothing, wherever it is read" do
    story do
      travel_to(t("2026-12-16 08:12")) { NoShows::Report.new(sarah, place, now: Time.current).call }
      travel_to(t("2026-12-16 08:20")) { NoShows::Answer.new(place, agree: false, now: Time.current, by: users(:daniel)).call }
      class_ends
      travel_to(t("2026-12-16 10:00")) { Disagreements::Write.new(place.reload, user: sarah, side: "student", text: "The gate camera shows it.", now: Time.current).call }
      @airwallex.refund_in_web_app(place.card_payments.sole.intent_id, 2000)
      travel_to t("2026-12-16 15:00")
      Disagreements::Decide.new(place.reload.disagreement, choice: "refunded-60", decision: "The camera shows it.", by: @staff, now: Time.current,
                                                           by_hand_cents: 2000, by_hand_paid_by: "coach").call
      CardRefundsJob.perform_now
      books_agree(t("2026-12-16 16:00"))
      assert_equal [ 0, 0 ], [ Admin::Students::Page.new(sarah, now: Time.current).spent_cents, PaidPages.moved_cents(sarah) ]
    end
  end

  private

  def story(weekly: false)
    with_payments do |airwallex|
      @airwallex = airwallex
      staff_read(t("2026-12-12 08:45"))
      give_card(sarah)
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: weekly, location_name: "Kallang Tennis Centre", capacity: 2,
                 rates: [ 1, 2 ].map { { students: _1, hourly_rate_cents: PRICE } } }
      @class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
      GroupClasses::Join.new(@class, sarah, now: Time.current, myself: true).call
      ClassPaymentsJob.perform_now
      yield
    end
  end

  def place = @class.places.find_by!(payer: sarah)

  def class_ends
    travel_to t("2026-12-16 09:01")
    ClassPaymentsJob.perform_now
  end

  def dispute(at, status, stage: "CHARGEBACK")
    travel_to t(at)
    intent = place.card_payments.find_by!(status: "charged").intent_id
    @airwallex.dispute_becomes("dispute", intent_id: intent, stage: stage, status: status, amount_cents: PRICE)
    Payments::Chargeback.new("dispute", now: Time.current).call
  end

  def send_payouts
    staff_read(Time.current)
    Payouts::Approve.new(staff: @staff, now: Time.current).call
    perform_enqueued_jobs(only: SendPayoutJob)
  end

  def payout_becomes(state)
    @airwallex.payout_becomes(@airwallex.payouts.keys.last, state, failure_reason: ("Invalid account" if state == "FAILED"))
    Payouts::Sync.new(Payout.order(:created_at).last, now: Time.current).call
  end

  def student_line
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:sarah_koh)
    response.parsed_body.to_s[/S\$60 (?:charged|not paid)[^"]*/]
  end

  # What the coach's class screen says under Sarah's name.
  def class_screen(line = :dispute_line) = GroupClasses::Details.call(GroupClass.find(@class.id), now: Time.current)[:students].sole[line]

  def staff_page(path)
    staff_read(Time.current)
    get "/admin/#{path}"
    css_select("main").text.squish
  end

  def notices = Notification.where(user: users(:daniel)).order(:created_at).filter_map { Push::Words.new(_1).message&.body }
end
