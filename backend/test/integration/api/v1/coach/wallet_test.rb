require "test_helper"

# The Wallet tab: available and pending money, and withdrawing. Daniel's sample money: S$6,510.24
# earned, S$5,034.56 withdrawn, and James Wong's late cancellation this morning still pending.
class CoachWalletApiTest < ActionDispatch::IntegrationTest
  include IdsChecked
  def daniel = coach_profiles(:daniel)

  def wallet_at(text, as: :daniel)
    travel_to(t(text)) { get "/api/v1/coach/wallet", headers: auth(as) }
    assert_response :ok
    response.parsed_body
  end

  test "GET /api/v1/coach/wallet matches docs/api/examples/coach_wallet.json" do
    body = wallet_at("2026-12-12 08:45")
    assert_matches_example "coach_wallet.json", body
    assert_equal [ 139_956, 7612 ], [ body["available_cents"], body["pending_cents"] ]
    assert_equal [ { "amount_cents" => 7612, "available_on" => "2026-12-14", "line" => "S$76.12 available from Mon 14 Dec" } ],
                 body["pending"]
    assert_equal({ "amount_cents" => 139_956, "withdraw_by" => "2026-12-12T23:59:00+08:00", "paid_on" => "2026-12-13",
                   "paid_line" => "To be paid on Sun 13 Dec.", "line" => "Withdraw by Sat 12 Dec, 11:59 pm to be paid on Sun 13 Dec." }, body["withdraw"])
    assert_nil body["on_the_way"]
    assert_equal [ 503_456, "paid", "2026-12-06", "Paid on Sun 6 Dec" ],
                 body["withdrawals"].first.values_at("amount_cents", "status", "paid_on", "line")
  end

  test "the latest earnings come first, and a pending one says when it is available" do
    body = wallet_at("2026-12-12 08:45")
    assert_equal Coach::Wallet::EARNINGS_SHOWN, body["earnings"].size
    first = body["earnings"].first
    assert_equal [ "Late cancellation charge, James Wong", 7612, "2026-12-12T08:30:00+08:00", "2026-12-14" ],
                 first.values_at("title", "amount_cents", "earned_at", "available_on")
    assert(body["earnings"].drop(1).all? { _1["available_on"].nil? })
    assert_equal "Lesson with Alex Tan", body["earnings"].second["title"]
    assert_includes body["earnings"].pluck("title"), "Package paid upfront"
  end

  test "a row is dated by its lesson's day, not by a charge that came after midnight" do
    lesson = lessons(:priya_done)
    lesson.update_columns(starts_at: t("2026-12-09 22:30"), ends_at: t("2026-12-09 23:30"))
    earning = CoachEarning.create!(coach_profile: daniel, lesson: lesson, amount_cents: 5_000, source: "lesson_charge",
                                   earned_at: t("2026-12-10 00:15"))
    row = wallet_at("2026-12-12 08:45")["earnings"].find { _1["id"] == earning.id }
    assert_equal [ "2026-12-10T00:15:00+08:00", "2026-12-09" ], row.values_at("earned_at", "dated_on")
  end

  test "a refund or chargeback for an older lesson is dated the day it happened, as the list is ordered" do
    lesson = lessons(:priya_done)
    refund = CoachEarning.create!(coach_profile: daniel, lesson: lesson, amount_cents: -2_000, source: "refund",
                                  earned_at: t("2026-12-12 08:40"))
    body = wallet_at("2026-12-12 08:45")
    row = body["earnings"].find { _1["id"] == refund.id }
    assert_equal "2026-12-12", row["dated_on"]
    assert_operator lesson.starts_at.in_time_zone.to_date, :<, Date.new(2026, 12, 12)
  end

  test "a cancellation charge is dated the day the lesson was called off" do
    first = wallet_at("2026-12-12 08:45")["earnings"].first
    assert_equal [ "Late cancellation charge, James Wong", "2026-12-12" ], first.values_at("title", "dated_on")
  end

  test "a cancelled lesson's row says why it paid: cancelled late, or the weather" do
    assert_equal "Late cancellation charge, James Wong", wallet_at("2026-12-12 08:45")["earnings"].first["title"]
    cancellations(:james_wong_late).update_columns(reason: "weather", inside_window: false)
    assert_equal "Weather cancellation, James Wong", wallet_at("2026-12-12 08:45")["earnings"].first["title"]
    cancellations(:james_wong_late).update_columns(reason: "coach")
    assert_equal "Cancelled lesson, James Wong", wallet_at("2026-12-12 08:45")["earnings"].first["title"]
  end

  test "package money has no lesson, so its row is dated the day it was earned" do
    earning = CoachEarning.create!(coach_profile: daniel, amount_cents: 96_500, source: "package_upfront", earned_at: t("2026-12-12 08:40"))
    row = wallet_at("2026-12-12 08:45")["earnings"].find { _1["id"] == earning.id }
    assert_equal "2026-12-12", row["dated_on"]
  end

  test "money is pending until 48 hours after its lesson's end, then available" do
    before = wallet_at("2026-12-14 16:59")
    assert_equal [ 139_956, 7612 ], [ before["available_cents"], before["pending_cents"] ]

    # On the day itself the time is said, as the money is still pending until then.
    assert_equal [ { "amount_cents" => 7612, "available_on" => "2026-12-14", "line" => "S$76.12 available from 5:00 pm today" } ], before["pending"]
    assert_equal [ "2026-12-14", "available from 5:00 pm today" ], before["earnings"].first.values_at("available_on", "waiting_line")
    assert_nil wallet_at("2026-12-13 23:59")["earnings"].first["waiting_line"]

    after = wallet_at("2026-12-14 17:00")
    assert_equal [ 147_568, 0 ], [ after["available_cents"], after["pending_cents"] ]
    assert_empty after["pending"]
    assert_nil after["earnings"].first["available_on"]
  end

  test "money of two lessons that becomes available today at different times is said for each time" do
    lesson = lessons(:priya_done)
    lesson.update_columns(starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:00"))
    CoachEarning.where(lesson: lesson).delete_all
    earn = ->(cents, source) { CoachEarning.create!(coach_profile: daniel, lesson: lesson, amount_cents: cents, source: source, earned_at: t("2026-12-12 10:05")) }
    earn.(5_000, "lesson_charge")
    lines = -> { wallet_at("2026-12-14 09:00")["pending"].pluck("line") }
    assert_equal [ "S$50 available from 10:00 am today", "S$76.12 available from 5:00 pm today" ], lines.call
    earn.(-5_180, "refund")
    assert_equal "S$1.80 comes off at 10:00 am today", lines.call.first
    assert_equal [ "S$74.32 available from Mon 14 Dec" ], wallet_at("2026-12-13 09:00")["pending"].pluck("line")
  end

  test "what students still owe is said apart from the figures, until it is paid or HiCoach pays the coach" do
    assert_nil wallet_at("2026-12-12 08:45")["unpaid_line"]
    owe = ->(name) { UnpaidCharge.create!(lesson: lessons(name), payer: lessons(name).payer, amount_cents: 8000, reason: "issuer_declined") }
    first = owe.call(:alex_sun)
    body = wallet_at("2026-12-12 08:45")
    assert_equal "S$80 for a lesson isn't paid yet. Your share is added once the student pays.", body["unpaid_line"]
    assert_equal [ 139_956, 7612 ], body.values_at("available_cents", "pending_cents")

    owe.call(:priya_done)
    assert_equal "S$160 for 2 lessons isn't paid yet. Your share is added once the students pay.", wallet_at("2026-12-12 08:45")["unpaid_line"]

    first.update!(paid_at: t("2026-12-12 08:00"))
    UnpaidCharge.owing.update_all(covered_at: t("2026-12-12 08:00"))
    assert_nil wallet_at("2026-12-12 08:45")["unpaid_line"]
  end

  test "upfront package money is available at once" do
    CoachEarning.create!(coach_profile: daniel, amount_cents: 96_500, source: "package_upfront", earned_at: t("2026-12-12 08:40"))
    body = wallet_at("2026-12-12 08:45")
    assert_equal [ 236_456, 7612 ], [ body["available_cents"], body["pending_cents"] ]
    assert_equal [ "Package paid upfront", nil ], body["earnings"].first.values_at("title", "available_on")
  end

  test "withdrawing takes everything available and leaves what is pending" do
    travel_to t("2026-12-12 08:45") do
      assert_difference -> { daniel.withdrawals.count }, 1 do
        post "/api/v1/coach/withdrawals", headers: auth(:daniel)
      end
    end
    assert_response :created
    body = response.parsed_body
    assert_matches_example "coach_wallet.json", body
    assert_equal [ 0, 7612, 0 ], [ body["available_cents"], body["pending_cents"], body["withdraw"]["amount_cents"] ]
    assert_equal({ "amount_cents" => 139_956, "paid_on" => "2026-12-13", "line" => "S$1,399.56 is to be paid on Sun 13 Dec." },
                 body["on_the_way"])
    assert_equal [ 139_956, "requested", "To be paid on Sun 13 Dec" ], body["withdrawals"].first.values_at("amount_cents", "status", "line")

    withdrawal = daniel.withdrawals.order(:requested_at).last
    assert_equal [ 139_956, "requested", Date.new(2026, 12, 13), t("2026-12-12 08:45") ],
                 [ withdrawal.amount_cents, withdrawal.status, withdrawal.paid_on, withdrawal.requested_at ]
    assert_equal 64, withdrawal.coach_earnings.count
    assert_equal 139_956 + 503_456, withdrawal.coach_earnings.sum(:amount_cents)
    assert_nil coach_earnings(:james_wong_late_earning).reload.withdrawal_id
  end

  # Staff approve each payout, so its Sunday can pass with the money still here.
  test "a payout whose Sunday passed without approval says it waits for it, never a day that is over" do
    travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/withdrawals", headers: auth(:daniel) }
    lines = ->(at) { travel_to(t(at)) { get "/api/v1/coach/wallet", headers: auth(:daniel) }; [ response.parsed_body["withdrawals"].first["line"], response.parsed_body.dig("on_the_way", "line") ] }
    assert_equal [ "To be paid on Sun 13 Dec", "S$1,399.56 is to be paid on Sun 13 Dec." ], lines.("2026-12-13 22:00")
    assert_equal [ "Waiting for HiCoach's approval", "S$1,399.56 is waiting for HiCoach's approval." ], lines.("2026-12-14 08:00")
    daniel.withdrawals.order(:requested_at).last.update!(status: "sending")
    assert_equal [ "On its way to your bank", "S$1,399.56 is on its way to your bank." ], lines.("2026-12-14 09:00")
  end

  test "a withdrawal approved before the bank account was changed says that it goes to the old one, beside the new one's line" do
    travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/withdrawals", headers: auth(:daniel) }
    old = daniel.bank_accounts.current.first
    withdrawal = daniel.withdrawals.order(:requested_at).last
    withdrawal.update!(status: "sending")
    sent = { staff: users(:nina), amount_cents: withdrawal.amount_cents, recipient_id: old.recipient_id, bank: old.bank, last4: old.last4 }
    withdrawal.payouts.create!(**sent, request_id: "ask_1", status: "sent")
    # A later one, to an account they had in between, failed: the first was made after all.
    withdrawal.payouts.create!(**sent, recipient_id: "ben_2", last4: "2222", request_id: "ask_2", status: "failed", created_at: 1.minute.from_now)
    with_payments do
      travel_to(t("2026-12-13 09:00")) do
        headers = auth(:daniel)
        put "/api/v1/coach/bank_account", params: { bank: "ocbc", account_number: "5012345678", account_name: "Daniel Reyes" }, headers: headers, as: :json
        assert_response :ok
        get "/api/v1/coach/wallet", headers: headers
      end
    end
    assert_equal [ "On its way to your #{old.line}", "S$1,399.56 is on its way to your #{old.line}." ],
                 [ response.parsed_body["withdrawals"].first["line"], response.parsed_body.dig("on_the_way", "line") ]
    assert_match(/\AWithdrawals go to your OCBC account ending 5678\. .* The first withdrawal there can be paid on Sun 20 Dec\./, response.parsed_body.dig("bank_account", "line"))
  end

  test "there is nothing to withdraw twice, and Home's wallet goes down" do
    travel_to t("2026-12-12 08:45") do
      headers = auth(:daniel)
      post "/api/v1/coach/withdrawals", headers: headers
      post "/api/v1/coach/withdrawals", headers: headers
      assert_response :conflict
      # The wallet's own line for the one already made.
      assert_equal [ "nothing_to_withdraw", "S$1,399.56 is to be paid on Sun 13 Dec." ], response.parsed_body["error"].values_at("code", "message")
      assert_equal 1, daniel.withdrawals.where(status: "requested").count

      # Home's wallet is what can be withdrawn now, as the Wallet tab (issue #248): nothing, with
      # James Wong's cancellation still pending.
      get "/api/v1/coach/home", headers: headers
      assert_equal [ 0, 7612, false ], response.parsed_body["money"].values_at("wallet_cents", "pending_cents", "can_withdraw")
    end
  end

  test "a withdrawal after Saturday midnight is paid the Sunday after" do
    travel_to t("2026-12-13 00:05") do
      post "/api/v1/coach/withdrawals", headers: auth(:daniel)
    end
    assert_response :created
    assert_equal Date.new(2026, 12, 20), daniel.withdrawals.order(:requested_at).last.paid_on
    assert_equal "S$1,399.56 is to be paid on Sun 20 Dec.", response.parsed_body.dig("on_the_way", "line")
  end

  test "a withdrawal the bank turned away is said before one still to be paid" do
    # The wallet has S$50 less to withdraw, because this one holds no earnings of its own.
    travel_to t("2026-12-12 08:45") do
      failed = daniel.withdrawals.create!(amount_cents: 5000, requested_at: 1.week.ago, paid_on: Date.new(2026, 12, 6), status: "failed")
      post "/api/v1/coach/withdrawals", headers: auth(:daniel)
      assert_equal({ "amount_cents" => 139_956, "paid_on" => "2026-12-13",
                     "line" => "S$50 couldn't be paid: check your bank account. S$1,349.56 is to be paid on Sun 13 Dec." },
                   response.parsed_body["on_the_way"])
      assert_equal "failed", failed.reload.status
    end
  end

  test "two withdrawals for different Sundays are each said with their own day" do
    # Saturday's isn't sent yet when the coach withdraws again on Sunday morning, for the Sunday after.
    daniel.withdrawals.create!(amount_cents: 5000, requested_at: t("2026-12-12 20:00"), paid_on: Date.new(2026, 12, 13))
    travel_to(t("2026-12-13 09:00")) { post "/api/v1/coach/withdrawals", headers: auth(:daniel) }
    body = response.parsed_body
    assert_equal [ "To be paid on Sun 20 Dec", "To be paid on Sun 13 Dec" ], body["withdrawals"].first(2).map { _1["line"] }
    assert_equal({ "amount_cents" => 139_956, "paid_on" => "2026-12-20",
                   "line" => "S$50 is to be paid on Sun 13 Dec. S$1,349.56 is to be paid on Sun 20 Dec." }, body["on_the_way"])
  end

  test "a withdrawal on hold isn't promised for its Sunday at the top of the wallet" do
    held = daniel.withdrawals.create!(amount_cents: 5000, requested_at: t("2026-12-12 08:00"), paid_on: Date.new(2026, 12, 13),
                                      held_at: t("2026-12-12 08:30"), held_reason: "Checking a report")
    body = wallet_at("2026-12-12 08:45")
    assert_equal "On hold while HiCoach checks it", body["withdrawals"].find { _1["id"] == held.id }["line"]
    assert_equal "S$50 is on hold while HiCoach checks it.", body.dig("on_the_way", "line")
  end

  test "money already with the bank is said apart from money still to be sent" do
    daniel.withdrawals.create!(amount_cents: 5000, requested_at: t("2026-12-12 20:00"), paid_on: Date.new(2026, 12, 13), status: "sending")
    daniel.withdrawals.create!(amount_cents: 7000, requested_at: t("2026-12-13 09:00"), paid_on: Date.new(2026, 12, 20))
    assert_equal "S$50 is on its way to your bank. S$70 is to be paid on Sun 20 Dec.",
                 wallet_at("2026-12-13 10:00").dig("on_the_way", "line")
  end

  test "a coach who has earned nothing has an empty wallet and nothing to withdraw" do
    body = wallet_at("2026-12-12 08:45", as: :other_coach)
    assert_equal [ 0, 0, [], [], [] ], body.values_at("available_cents", "pending_cents", "pending", "withdrawals", "earnings")
    assert_equal 0, body["withdraw"]["amount_cents"]

    post "/api/v1/coach/withdrawals", headers: auth(:other_coach)
    assert_response :conflict
  end

  test "a coach who taught on credit from the old app reads why it isn't in the wallet, for 30 days" do
    line = ->(at) { wallet_at(at)["moved_credit_line"] }
    batch = give_credit(users(:sarah_koh), 60, source: "moved")
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    Credits::TopUp.call(batch)
    assert_nil line.("2026-12-12 08:45"), "booked, not taught yet"

    lesson.reload.update!(status: "completed")
    assert_equal "used", lesson.credit_uses.sole.status
    assert_equal "Credit from the old app adds nothing to your wallet.", line.("2026-12-15 12:00")
    assert_nil line.("2027-01-15 12:00")

    batch.update!(source: "refund")
    assert_nil line.("2026-12-15 12:00")
  end

  test "a coach who taught a lesson paid for in the old app reads why it isn't in the wallet, for 30 days" do
    line = ->(at) { wallet_at(at)["moved_credit_line"] }
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), paid_in_old_app: true)
    moved = V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id, created_at: t("2026-12-14 02:00"))
    assert_nil line.("2026-12-14 08:45"), "not taught yet"

    lesson.update_columns(status: "completed")
    assert_equal "A lesson paid for in the old app adds nothing to your wallet.", line.("2026-12-15 12:00")
    assert_nil line.("2027-01-15 12:00")

    moved.update!(created_at: t("2026-12-16 02:00"))
    assert_nil line.("2026-12-16 12:00"), "taught in the old app"
  end

  test "a coach from the old app reads for 30 days that what they earned there isn't counted here" do
    line = ->(at) { wallet_at(at)["moved_credit_line"] }
    coach = users(:daniel).coach_profile
    V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: coach.id, created_at: t("2026-12-12 01:00"))
    assert_equal "What you earned in the old app isn't counted here.", line.("2026-12-12 08:45")
    assert_nil line.("2027-01-11 08:45")
  end

  test "where payments are off no bank account is asked for" do
    body = wallet_at("2026-12-12 08:45", as: :other_coach)
    assert_nil body["bank_account"]
    assert_equal Coach::Wallet::NOTICE, body["notice"]
  end

  test "where payouts can be sent, the wallet shows the bank account they go to" do
    with_payments do
      body = wallet_at("2026-12-12 08:45")
      assert_equal({ "needed" => false, "line" => "Withdrawals go to your DBS / POSB account ending 4321." }, body["bank_account"])
      assert_nil body["notice"]

      travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/withdrawals", headers: auth(:daniel) }
      assert_response :created
      assert_equal 139_956, response.parsed_body.dig("on_the_way", "amount_cents")
    end
  end

  test "a coach with no bank account is asked for one and can't withdraw until it is added" do
    mei = coach_profiles(:mei)
    CoachEarning.create!(coach_profile: mei, amount_cents: 5000, source: "package_upfront", earned_at: t("2026-12-12 08:00"))
    with_payments do
      body = wallet_at("2026-12-12 08:45", as: :other_coach)
      assert_equal({ "needed" => true, "line" => "Add your bank account to withdraw." }, body["bank_account"])
      assert_equal 5000, body["available_cents"]

      post "/api/v1/coach/withdrawals", headers: auth(:other_coach)
      assert_response :conflict
      assert_equal [ "bank_account_needed", "Add your bank account before you withdraw." ],
                   response.parsed_body["error"].values_at("code", "message")
      assert_equal 0, mei.withdrawals.count

      put "/api/v1/coach/bank_account", params: { bank: "dbs", account_number: "123456789", account_name: "Tan Mei Ling" },
                                        headers: auth(:other_coach), as: :json
      post "/api/v1/coach/withdrawals", headers: auth(:other_coach)
      assert_response :created
      assert_equal 5000, mei.withdrawals.sole.amount_cents
    end
  end

  test "one that failed and was used up stays in the list, with what took it, and counts for nothing" do
    before = wallet_at("2026-12-12 08:45")
    CoachEarning.create!(coach_profile: daniel, amount_cents: -4000, source: "refund", earned_at: t("2026-12-06 13:00"))
    owed = wallet_at("2026-12-12 08:45")
    daniel.withdrawals.create!(amount_cents: 0, reduced_cents: 4000, status: "used_up", requested_at: t("2026-12-04 10:00"), paid_on: Date.new(2026, 12, 6))
    after = wallet_at("2026-12-12 08:45")

    row = after["withdrawals"].find { _1["status"] == "used_up" }
    assert_equal [ 0, "Couldn't be paid. It isn't sent again: the S$40 covers a payment a student gets back" ], row.values_at("amount_cents", "line")
    assert_equal before["withdrawals"].size + 1, after["withdrawals"].size
    assert_equal owed.except("withdrawals"), after.except("withdrawals")
  end

  test "older withdrawals come 20 a page, newest first, each once, and never another coach's" do
    45.times do |i|
      daniel.withdrawals.create!(amount_cents: 1_000 + i, status: "paid", requested_at: t("2026-11-01 10:00") - i.weeks, paid_on: Date.new(2026, 11, 1) - i.weeks)
    end
    first = wallet_at("2026-12-12 08:45").values_at("withdrawals", "withdrawals_next_page")
    pages = [ first ]
    while (page = pages.last.last)
      travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/withdrawals", params: { page: page }, headers: auth(:daniel) }
      assert_response :ok
      pages << response.parsed_body.values_at("withdrawals", "next_page")
    end
    assert_equal [ 20, 20, 6 ], pages.map { _1.first.size }
    rows = pages.flat_map(&:first)
    assert_equal daniel.withdrawals.order(requested_at: :desc).pluck(:id), rows.pluck("id")
    assert_equal first.first.first.keys, rows.last.keys
    assert_equal "Paid on Sun 28 Dec 2025", rows.last["line"], "a day of an earlier year says its year"

    get "/api/v1/coach/withdrawals", params: { page: "x" }, headers: auth(:daniel)
    assert_equal first.first.pluck("id"), response.parsed_body["withdrawals"].pluck("id")
    get "/api/v1/coach/withdrawals"
    assert_response :unauthorized
  end

  test "20 withdrawals exactly have no page after them" do
    (20 - daniel.withdrawals.count).times do |i|
      daniel.withdrawals.create!(amount_cents: 1_000, status: "paid", requested_at: t("2026-11-01 10:00") - i.weeks, paid_on: Date.new(2026, 11, 1) - i.weeks)
    end
    body = wallet_at("2026-12-12 08:45")
    assert_equal [ 20, nil ], [ body["withdrawals"].size, body["withdrawals_next_page"] ]
  end

  test "the wallet is for coaches only" do
    get "/api/v1/coach/wallet"
    assert_response :unauthorized
    get "/api/v1/coach/wallet", headers: auth(:lisa)
    assert_response :forbidden
    post "/api/v1/coach/withdrawals", headers: auth(:lisa)
    assert_response :forbidden
  end
end
