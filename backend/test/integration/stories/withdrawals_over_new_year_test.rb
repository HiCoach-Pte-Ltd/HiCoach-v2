require "test_helper"
require "support/words_match_money"
require "support/books_agree"
require_relative "../admin/admin_test_helper"

# Daniel's withdrawals over five weeks, on the coach app's and the admin panel's own requests, with everything that can
# come between: a package used in two years, a fee that changes on 5 January, two presses in a row, a new bank account
# while a transfer is on its way, a transfer the bank turns away, a bank dispute between asking and paying, and
# Airwallex's answer lost. After each step the wallet, Home, Earnings, the statements and staff's pages agree
# (BooksAgree). Worked out by hand first:
#
#   10 hours of tennis for S$955: the fee is 3.6% (S$34.38) + S$0.50 + 10 x S$0.50 = S$39.88, so S$915.12 for Daniel,
#   S$91.51 for each hour.  A lesson at S$80: S$76.12 with 3.6% + S$1, S$75.80 once the fee is 4% + S$1.
#
#   17 Dec  1 h from the package        91.51   withdrawn Sat 19 Dec, paid Sun 20 Dec
#   29 Dec  1 h from the package        91.51   withdrawn Thu 31 Dec, sent and turned away Sun 3 Jan, paid Sun 10 Jan: the new account waits until then
#    6 Jan  card, booked in December    76.12 ) withdrawn Sat 9 Jan: 151.92
#    7 Jan  card, booked on 5 January   75.80 ) the bank takes S$80 of the 6th back, so 71.92 is paid on Sun 10 Jan
#   12 Jan  1 h from the package        91.51   waits until 14 Jan
class WithdrawalsOverNewYearTest < ActionDispatch::IntegrationTest
  include IdsChecked
  include ActiveJob::TestHelper
  include AdminTestHelper
  include WordsMatchMoney
  include BooksAgree

  setup { empty_books }

  test "each withdrawal pays what the wallet said, to the account Daniel has then, once" do
    with_payments do |airwallex|
      @airwallex = airwallex
      staff_read(t("2026-12-12 09:00"))
      CoachStudent.find_or_create_by!(coach_profile: coach, payer: sarah, learner: learners(:sarah_koh)) { _1.joined_on = Date.new(2026, 12, 1) }
      give_card(sarah)
      Fees::Change.enter!(staff: @staff, percent: "4", flat: "1", package_flat: "0.50", package_hour: "0.50", starts_on: "2027-01-05")
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "per_lesson")
      Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), sarah, now: Time.current).call

      # The package's first hour: two presses, one withdrawal.
      teach("2026-12-17 10:00")
      assert_equal [ 0, 9_151 ], wallet_at("2026-12-19 10:59").values_at("available_cents", "pending_cents")
      withdraw("2026-12-19 11:00")
      assert_response :created
      withdraw("2026-12-19 11:00")
      assert_equal [ 409, "nothing_to_withdraw" ], [ response.status, response.parsed_body.dig("error", "code") ]
      assert_equal "S$91.51 is to be paid on Sun 20 Dec.", wallet_at("2026-12-19 11:01").dig("on_the_way", "line")
      approve("2026-12-20 09:00")
      bank_says("PAID", "2026-12-20 09:05")
      assert_equal [ "Paid on Sun 20 Dec" ], lines("2026-12-20 09:06")

      # Its second hour, in the same year. Daniel changes his account while the transfer is on its way to the old one.
      teach("2026-12-29 10:00")
      withdraw("2026-12-31 11:00")
      approve("2027-01-03 09:00")
      new_account("2027-01-03 09:02")
      bank_says("FAILED", "2027-01-03 09:05")
      assert_equal [ "Couldn't be paid. HiCoach will send it again, to your new bank account, on Sun 10 Jan", "Paid on Sun 20 Dec 2026" ], lines("2027-01-03 09:06")

      # Two lessons on the card, one booked before the fee changed and one after. The bank takes the first back on
      # Saturday night, and Airwallex's answer is lost on Sunday.
      book_card("2027-01-04 10:00", "2027-01-06 10:00")
      disputed = CardPayment.order(:created_at).last
      book_card("2027-01-05 10:00", "2027-01-07 10:00")
      [ "2027-01-06 11:00", "2027-01-07 11:00" ].each { settle(t(_1)) }
      withdraw("2027-01-09 11:00")
      assert_equal 15_192, Withdrawal.order(:requested_at).last.amount_cents
      travel_to t("2027-01-09 22:00")
      @airwallex.dispute_becomes("dispute", intent_id: disputed.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8_000)
      Payments::Chargeback.new("dispute", now: Time.current).call
      assert_equal "To be paid on Sun 10 Jan, less S$80 for a payment a student gets back", lines("2027-01-09 22:01").first
      @airwallex.lose_answer = true
      approve("2027-01-10 09:00", payouts: 2)
      @airwallex.lose_answer = false
      travel_to(t("2027-01-10 09:05")) { PayoutsJob.perform_now }
      bank_says("PAID", "2027-01-10 09:10", payouts: 2)
      assert_equal [ [ "4321", 9_151 ], [ "4321", 9_151 ], [ "7890", 7_192 ], [ "7890", 9_151 ] ], Payout.order(:created_at).pluck(:last4, :amount_cents).sort

      # The package's third hour waits. Everything Daniel earned is in his bank or in the wallet.
      teach("2027-01-12 10:00")
      wallet = wallet_at("2027-01-12 12:00")
      assert_equal [ 0, 9_151, nil ], wallet.values_at("available_cents", "pending_cents", "on_the_way")
      sent = @airwallex.payouts.values.map { [ _1[:amount_cents], _1[:state] ] }
      assert_equal [ [ 9_151, "PAID" ], [ 9_151, "FAILED" ], [ 9_151, "PAID" ], [ 7_192, "PAID" ] ], sent
      # The package's S$955 is shared out as Daniel receives it: S$95.50 for each hour, S$95.49 for the third.
      assert_equal [ [ 19_100, 798, 18_302 ], [ 17_549, 1_206, 16_343 ] ], [ 2026, 2027 ].map { |year| statement(year) }
    end
  end

  private

  def wallet_at(at) = books_agree(t(at))
  def lines(at) = wallet_at(at)["withdrawals"].pluck("line")

  # An hour the package pays for, booked the day before.
  def teach(starts_at)
    travel_to t(starts_at) - 1.day
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour)
    settle(lesson.ends_at)
  end

  # An hour on the card: another sport, which the package's credit can't pay for.
  def book_card(at, starts_at)
    travel_to t(at)
    create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, sport: Sport.find_or_create_by!(name: "Padel"))
    CardHoldsJob.perform_now
  end

  def withdraw(at)
    travel_to t(at)
    post "/api/v1/coach/withdrawals", headers: auth(:daniel)
  end

  # Staff open Payouts and press the button as it stands there.
  def approve(at, payouts: 1)
    staff_read(t(at))
    get admin_payouts_path
    form = css_select("form[action='#{approve_admin_payouts_path}'] input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }
    perform_enqueued_jobs(only: SendPayoutJob) { post approve_admin_payouts_path, params: form }
    follow_redirect!
    assert_includes response.body, "Approved. #{payouts == 1 ? "1 payout is" : "#{payouts} payouts are"} being sent"
  end

  def bank_says(state, at, payouts: 1)
    @airwallex.payouts.keys.last(payouts).each { |id| @airwallex.payout_becomes(id, state, failure_reason: ("Account closed" if state == "FAILED")) }
    travel_to(t(at)) { PayoutsJob.perform_now }
  end

  def new_account(at)
    travel_to t(at)
    put "/api/v1/coach/bank_account", headers: auth(:daniel), as: :json, params: { bank: "uob", account_number: "1234567890", account_name: "Daniel Reyes" }
    assert_response :ok
  end

  def statement(year) = Coach::IncomeStatement.new(coach, year: year, now: Time.current).then { [ _1.paid, _1.fee, _1.received ] }
end
