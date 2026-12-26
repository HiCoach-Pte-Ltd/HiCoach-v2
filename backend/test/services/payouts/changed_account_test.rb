require "test_helper"

# The first payout to a bank account that took another one's place (spec, "Payouts and earnings", Q81): on the first
# Sunday with 3 whole days before it. Daniel has S$1,399.56 to withdraw and a DBS account ending 4321; he changes it to
# a UOB account ending 7890. In December 2026 the 10th is a Thursday, and the Sundays are the 13th, 20th and 27th.
class PayoutsChangedAccountTest < ActiveSupport::TestCase
  include IdsChecked
  include ActiveJob::TestHelper

  def daniel = coach_profiles(:daniel)
  def nina = users(:nina)
  def at(time, &) = travel_to(t(time), &)

  setup do
    @fake = Payments.gateway = Payments::Fake.new
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    at("2026-11-01 09:00") { daniel.bank_accounts.sole.update!(created_at: Time.current) }
  end
  teardown { Payments.gateway = nil }

  def change(time, coach: daniel, bank: "uob", number: "1234567890")
    at(time) { Coach::SaveBankAccount.new(coach, bank: bank, account_number: number, account_name: "Daniel Reyes", now: Time.current).call }
  end

  def withdraw(time) = at(time) { Coach::Withdraw.new(daniel, now: Time.current).call }
  def wallet(time) = at(time) { Coach::Wallet.new(CoachProfile.find(daniel.id)).call }
  def due(time) = Payouts::List.new(now: t(time)).due.map { [ _1.problem, _1.waits_for ] }
  def told = Notification.where(user: daniel.user, kind: "bank_account_changed")

  # What staff do on any Sunday, and nothing more: they approve the list. The account number the money went to, if any.
  def approve(time)
    before = @fake.payouts.size
    at(time) do
      Payouts::Approve.new(staff: nina, now: Time.current).call
      perform_enqueued_jobs(only: SendPayoutJob)
    end
    @fake.payouts.values.drop(before).map { [ @fake.recipients[_1[:recipient_id]]&.fetch(:account_number), _1[:amount_cents] ] }
  rescue Admin::Refused => e
    e.message
  end

  # The sentence of each email about a changed bank account that names the Sunday.
  def emails
    perform_enqueued_jobs(only: SendEmailJob)
    ActionMailer::Base.deliveries.map { _1.text_part.body.to_s[/The first withdrawal[^.]*\./] }
  end

  # What Airwallex says of the last transfer.
  def bank_says(state, time)
    @fake.payout_becomes(@fake.payouts.keys.last, state, failure_reason: ("Account closed" if state == "FAILED"))
    at(time) { PayoutsJob.perform_now }
  end

  test "changed by Wednesday it is this week's Sunday, from Thursday on the one after" do
    days = { "2026-12-06 23:59" => 13, "2026-12-07 00:00" => 13, "2026-12-09 23:59" => 13, "2026-12-10 00:00" => 20, "2026-12-12 12:00" => 20,
             "2026-12-13 00:00" => 20, "2026-12-13 23:59" => 20, "2026-12-14 00:00" => 20 }
    assert_equal days.values.map { Date.new(2026, 12, _1) }, days.keys.map { CoachBankAccount.pays_from(t(_1)) }
  end

  test "a withdrawal asked for before the change waits, the wallet says until when, and it goes on that Sunday by itself" do
    withdraw "2026-12-09 10:00"
    assert_equal "To be paid on Sun 13 Dec", wallet("2026-12-10 08:59")[:withdrawals].first[:line]
    change "2026-12-10 09:00"

    # Sunday the 13th and every day to Saturday: on staff's page with the reason, and never sent.
    waits = [ [ "Waits", "Waits: new bank account, since Thu 10 Dec. It can be sent from Sun 20 Dec" ] ]
    [ "2026-12-13 00:00", "2026-12-13 23:59", "2026-12-16 10:00", "2026-12-19 23:59" ].each do |time|
      assert_equal waits, due(time), time
      assert_equal "There is nothing to send.", approve(time), time
      shown = wallet(time)
      assert_equal "Withdrawals go to your UOB account ending 7890. Your bank account was changed on Thu 10 Dec. The first withdrawal there can be paid on " \
                   "Sun 20 Dec. Wasn't you? Write to hello@hicoach.app.", shown.dig(:bank_account, :line), time
      assert_equal [ "To be paid on Sun 20 Dec", "2026-12-20" ], shown[:withdrawals].first.values_at(:line, :paid_on), time
      assert_equal [ "2026-12-20", "S$1,399.56 is to be paid on Sun 20 Dec." ], shown[:on_the_way].values_at(:paid_on, :line), time
    end
    assert_empty @fake.payouts

    # Nobody has touched it since: from midnight it is on the list like any other.
    assert_equal [ [ nil, nil ] ], due("2026-12-20 00:00")
    assert_equal "Withdrawals go to your UOB account ending 7890.", wallet("2026-12-20 00:00").dig(:bank_account, :line)
    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-20 09:00")
    bank_says "PAID", "2026-12-20 09:05"
    assert_equal "Paid on Sun 20 Dec", wallet("2026-12-20 09:06")[:withdrawals].first[:line]
  end

  test "a Sunday staff missed doesn't lose it: it is on the list on every day after" do
    withdraw "2026-12-09 10:00"
    change "2026-12-10 09:00"
    assert_equal "Waiting for HiCoach's approval", wallet("2026-12-21 09:00")[:withdrawals].first[:line]
    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-23 09:00")
  end

  test "changed by Wednesday, nothing is later than it was" do
    withdraw "2026-12-08 10:00"
    change "2026-12-09 23:00"
    assert_equal [ "To be paid on Sun 13 Dec", "2026-12-13" ], wallet("2026-12-10 09:00")[:withdrawals].first.values_at(:line, :paid_on)
    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-13 09:00")
  end

  test "a withdrawal made after the change names the later Sunday before and after it is made, on Home too" do
    change "2026-12-10 09:00"
    shown = wallet("2026-12-10 09:05")
    assert_equal [ "2026-12-20", "Withdraw by Sat 19 Dec, 11:59 pm to be paid on Sun 20 Dec." ], shown[:withdraw].values_at(:paid_on, :line)
    home = at("2026-12-10 09:05") { Coach::HomeSummary.new(daniel, now: Time.current).call[:money] }
    assert_equal shown[:withdraw].slice(:withdraw_by, :paid_on), home.slice(:withdraw_by, :paid_on)

    assert_equal Date.new(2026, 12, 20), withdraw("2026-12-10 09:10").paid_on
    assert_empty due("2026-12-13 10:00")
    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-20 09:00")
    # Once it has been paid to, the Sundays are the usual ones again.
    assert_equal "2026-12-27", wallet("2026-12-21 09:00").dig(:withdraw, :paid_on)
  end

  test "the coach is told once, with the bank, the last 4 digits and the Sunday" do
    change "2026-12-10 09:00"
    message = Push::Words.new(told.sole).message
    assert_equal [ "Your bank account was changed", "/wallet" ], [ message.title, message.address ]
    assert_equal "The first withdrawal to your UOB account ending 7890 can be paid on Sun 20 Dec. Wasn't you? Write to hello@hicoach.app.", message.body
    assert_equal [ "The first withdrawal to the account ending 7890 can be paid on Sun 20 Dec." ], emails
  end

  test "a coach whose first payout waits for the check of the ID is promised no Sunday" do
    daniel.update!(id_checked_at: nil)
    change "2026-12-10 09:00"
    assert_equal "Your first payout waits until HiCoach has checked your ID. It can't go to your UOB account ending 7890 before Sun 20 Dec. " \
                 "Wasn't you? Write to hello@hicoach.app.", Push::Words.new(told.sole).message.body
    perform_enqueued_jobs(only: SendEmailJob)
    mail = ActionMailer::Base.deliveries.sole
    says = "Your first payout waits until HiCoach has checked your ID. It can't go to the account ending 7890 before Sun 20 Dec."
    [ mail.text_part.body.to_s, CGI.unescapeHTML(mail.html_part.body.to_s) ].each do |body|
      assert_includes body, says
      assert_not_includes body, "can be paid on"
    end
  end

  test "a withdrawal released while the new account waits goes on, on that Sunday" do
    withdrawal = withdraw "2026-12-09 10:00"
    at("2026-12-10 08:00") { Payouts::Hold.new(withdrawal, by: nina, now: Time.current).hold!("Asked the coach") }
    change "2026-12-10 09:00"
    at("2026-12-10 10:00") { Payouts::Hold.new(withdrawal, by: nina, now: Time.current).release! }
    message = Push::Words.new(Notification.where(user: daniel.user, kind: "payout_released").sole).message
    assert_equal "Your withdrawal of S$1,399.56 is no longer on hold. To be paid on Sun 20 Dec.", message.body
  end

  test "the morning email doesn't ask staff to approve what waits, until its Sunday" do
    withdraw "2026-12-09 10:00"
    change "2026-12-10 09:00"
    asked = ->(time) { at(time) { StaffWork.send(:to_approve, Time.current) } }
    assert_equal [ 0, 0, 1 ], [ "2026-12-13 08:00", "2026-12-19 08:00", "2026-12-20 08:00" ].map(&asked)
  end

  # HiCoach keeps only the last 4 digits, so it can't know that it is the same account.
  test "the same account typed again waits and is told too, from the day of the last typing" do
    withdraw "2026-12-09 10:00"
    change "2026-12-11 09:00", bank: "dbs", number: "0987654321"
    assert_equal 1, told.count
    assert_equal [ [ "Waits", "Waits: new bank account, since Fri 11 Dec. It can be sent from Sun 20 Dec" ] ], due("2026-12-13 09:00")

    change "2026-12-17 09:00", bank: "dbs", number: "0987654321"
    assert_equal 2, told.count
    assert_equal "Withdrawals go to your DBS / POSB account ending 4321. Your bank account was changed on Thu 17 Dec. The first withdrawal there can be paid on " \
                 "Sun 27 Dec. Wasn't you? Write to hello@hicoach.app.", wallet("2026-12-17 09:01").dig(:bank_account, :line)
    assert_equal "There is nothing to send.", approve("2026-12-20 09:00")
    assert_equal [ [ "0987654321", 139_956 ] ], approve("2026-12-27 09:00")
  end

  # The press's answer was lost, so the coach presses again.
  test "a first bank account pressed again within 10 minutes is still a first one: no wait, and nobody is told" do
    mei = coach_profiles(:mei)
    CoachEarning.create!(coach_profile: mei, amount_cents: 5000, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
    [ "2026-12-12 09:00:00", "2026-12-12 09:00:20", "2026-12-12 09:09:59" ].each { change _1, coach: mei }
    account = mei.bank_accounts.sole
    assert_equal [ nil, t("2026-12-12 09:00") ], [ account.pays_from, account.created_at ]
    assert_empty Notification.where(kind: "bank_account_changed")
    assert_empty emails
    at("2026-12-12 09:10") { Coach::Withdraw.new(mei, now: Time.current).call }
    assert_equal [ [ "1234567890", 5000 ] ], approve("2026-12-13 09:00")
  end

  test "a change pressed again within 10 minutes is one change: told once, and the same Sunday, also past midnight" do
    withdraw "2026-12-09 10:00"
    change "2026-12-09 23:55"
    change "2026-12-10 00:04"
    assert_equal 1, told.count
    assert_equal [ "The first withdrawal to the account ending 7890 can be paid on Sun 13 Dec." ], emails
    assert_equal [ Date.new(2026, 12, 13), Date.new(2026, 12, 9) ], daniel.bank_accounts.sole.then { [ _1.pays_from, _1.changed_on ] }
    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-13 09:00")
  end

  test "the same account sent again after 10 minutes, or another one before, is a change" do
    mei = coach_profiles(:mei)
    waits = -> { mei.bank_accounts.current.sole.pays_from }
    change "2026-12-10 09:00", coach: mei
    change "2026-12-10 09:10", coach: mei
    assert_equal [ Date.new(2026, 12, 20), 1 ], [ waits.call, Notification.where(user: mei.user, kind: "bank_account_changed").count ]

    mei.bank_accounts.destroy_all
    change "2026-12-10 10:00", coach: mei
    change "2026-12-10 10:01", coach: mei, number: "1234567891"
    assert_equal [ Date.new(2026, 12, 20), 2 ], [ waits.call, Notification.where(user: mei.user, kind: "bank_account_changed").count ]
  end

  test "a failed payout staff hold back after the change says it is on hold and names no day, until it is released" do
    withdrawal = withdraw "2026-12-09 10:00"
    approve "2026-12-13 09:00"
    bank_says "FAILED", "2026-12-13 09:05"
    change "2026-12-14 09:00"
    withdrawal.reload.update!(held_at: t("2026-12-14 10:00"), held_by: nina, held_reason: "Asked the coach")

    shown = wallet("2026-12-14 10:05")
    assert_equal "Couldn't be paid. It is on hold while HiCoach checks it", shown[:withdrawals].first[:line]
    assert_equal "S$1,399.56 is on hold while HiCoach checks it.", shown[:on_the_way][:line]
    assert_equal "There is nothing to send.", approve("2026-12-20 09:00")

    withdrawal.update!(held_at: nil, held_by: nil, held_reason: nil)
    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-20 09:30")
  end

  test "changed again while it waits, it counts from the last change, also when it is changed back" do
    withdraw "2026-12-09 10:00"
    change "2026-12-10 09:00"
    change "2026-12-17 09:00", bank: "dbs", number: "0987654321"
    assert_equal 2, told.count
    assert_equal "There is nothing to send.", approve("2026-12-20 09:00")
    assert_equal [ [ "0987654321", 139_956 ] ], approve("2026-12-27 09:00")
  end

  test "a first bank account doesn't wait, and nobody is told" do
    mei = coach_profiles(:mei)
    CoachEarning.create!(coach_profile: mei, amount_cents: 5000, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
    change "2026-12-12 09:00", coach: mei
    at("2026-12-12 09:05") { Coach::Withdraw.new(mei, now: Time.current).call }
    assert_equal [ [ "1234567890", 5000 ] ], approve("2026-12-13 09:00")
    assert_empty Notification.where(kind: "bank_account_changed")
  end

  test "a payout that failed waits for the corrected account too, and goes with that Sunday's list" do
    withdrawal = withdraw "2026-12-09 10:00"
    approve "2026-12-13 09:00"
    bank_says "FAILED", "2026-12-13 09:05"
    change "2026-12-14 09:00"

    shown = wallet("2026-12-14 09:05")
    assert_equal "Couldn't be paid. HiCoach will send it again, to your new bank account, on Sun 20 Dec", shown[:withdrawals].first[:line]
    assert_equal "S$1,399.56 is to be paid on Sun 20 Dec.", shown[:on_the_way][:line]
    assert_equal [ [ "Waits", "Waits: new bank account, since Mon 14 Dec. It can be sent from Sun 20 Dec" ] ], due("2026-12-14 10:00")
    again = -> { Payouts::Approve.new(staff: nina, now: t("2026-12-14 10:00"), only: withdrawal).call(bank_account_id: daniel.bank_accounts.current.sole.id) }
    assert_equal Payouts::Approve::CHANGED, assert_raises(Admin::Refused, &again).message

    assert_equal [ [ "1234567890", 139_956 ] ], approve("2026-12-20 09:00")
  end

  test "a list staff opened before the change doesn't send it" do
    withdraw "2026-12-09 10:00"
    list = Payouts::List.new(now: t("2026-12-13 09:00"))
    assert_equal 1, list.ready.size
    change "2026-12-13 09:01"
    Payouts::List.stub(:new, list) { assert_equal Payouts::Approve::CHANGED, approve("2026-12-13 09:02") }
    assert_empty @fake.payouts
    assert_equal "requested", daniel.withdrawals.find_by!(amount_cents: 139_956).status
  end

  test "a coach HiCoach removes waits for both, the 14 days and the new account, and is then paid" do
    withdraw "2026-12-09 10:00"
    at("2026-12-10 08:00") { Admin::CoachRemovals.remove(daniel, reason: "Stopped answering", by: nina, now: Time.current) }
    change "2026-12-24 09:00"   # as if just before: the 14 days end on this day, a Thursday
    assert_equal "Waits: new bank account, since Thu 24 Dec. It can be sent from Sun 3 Jan", due("2026-12-27 09:00").first.last
    assert_includes approve("2027-01-03 09:00"), [ "1234567890", 139_956 ]
  end

  test "a coach who closes the account reads the later Sunday, and is paid then without signing in" do
    ben = coach_profiles(:new_coach)
    CoachEarning.create!(coach_profile: ben, amount_cents: 7612, source: "package_upfront", earned_at: t("2026-12-01 09:00"))
    change "2026-11-02 09:00", coach: ben, bank: "dbs", number: "123459876"
    change "2026-12-10 09:00", coach: ben
    at "2026-12-10 09:05" do
      closing = Identity::CloseAccount.new(ben.user, now: Time.current)
      assert_includes closing.call.dig(:does, :lines), "The S$76.12 in your wallet is paid to your UOB account ending 7890 on Sun 20 Dec."
      closing.close!("CLOSE")
    end
    assert_equal "There is nothing to send.", approve("2026-12-13 09:00")
    assert_equal [ [ "1234567890", 7612 ] ], approve("2026-12-20 09:00")
  end
end
