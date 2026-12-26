require "test_helper"

# A coach's first payout waits until staff have checked their ID (D132, Joshua, 26 Dec 2026). Mei has S$50 in her wallet,
# asked for on Sat 12 Dec 2026, and nobody has checked her ID; Daniel's is checked, and he has S$1,399.56.
class PayoutsIdFirstTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  SATURDAY = "2026-12-12 08:45".freeze
  SUNDAY = "2026-12-13 10:00".freeze
  WAITS = "Waits until HiCoach has checked your ID".freeze

  def mei = coach_profiles(:mei)
  def daniel = coach_profiles(:daniel)
  def at(time, &) = travel_to(t(time), &)
  def nina = users(:nina)

  setup do
    @fake = Payments.gateway = Payments::Fake.new
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    daniel.update!(id_checked_at: t("2026-11-01 09:00"))
    mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678", created_at: t("2026-11-01 09:00"))
    earn(5000)
  end
  teardown { Payments.gateway = nil }

  def earn(cents) = CoachEarning.create!(coach_profile: mei, amount_cents: cents, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
  def withdraw(coach = mei, time = SATURDAY) = at(time) { Coach::Withdraw.new(coach, now: Time.current).call }
  def tick(time = SUNDAY, **ticked) = at(time) { Admin::Verification.new(mei.reload, by: nina, now: Time.current).give!("Saw passport", id: true, certificate: false, **ticked) }
  def list(time = SUNDAY) = Payouts::List.new(now: t(time))
  def due(time = SUNDAY) = list(time).due.map { [ _1.withdrawal.coach_profile.user.name, _1.problem, _1.waits_for, _1.id_waits ] }
  def wallet(time = SATURDAY) = at(time) { Coach::Wallet.new(CoachProfile.find(mei.id)).call }
  def home(time = SATURDAY) = at(time) { Coach::HomeSummary.new(CoachProfile.find(mei.id), now: Time.current).call.fetch(:money) }
  def id_row(coach = mei) = Coach::IdPictures.new(coach.reload).row

  # What staff approve goes to Airwallex, and arrives or fails there. Returns the amounts sent, or what staff read instead.
  def approve(time = SUNDAY, only: nil, ends: "PAID")
    before = @fake.payouts.keys
    at(time) do
      Payouts::Approve.new(staff: nina, now: Time.current, only: only).call
      perform_enqueued_jobs(only: SendPayoutJob)
      (@fake.payouts.keys - before).each { |id| @fake.payout_becomes(id, ends) }
      Payout.where(status: "sent").find_each { Payouts::Sync.new(_1, now: Time.current).call }
    end
    (@fake.payouts.keys - before).map { @fake.payouts.dig(_1, :amount_cents) }
  rescue Admin::Refused => e
    e.message
  end

  test "it waits, and goes with the next list once the ID is ticked, with no certificate" do
    asked = withdraw
    assert_equal [ [ "Mei Tan", "Waits", nil, true ] ], due
    assert_equal [ 0, 0 ], [ Payouts::List.due_count(t(SUNDAY)), StaffWork.send(:to_approve, t(SUNDAY)) ]
    assert_kind_of String, approve
    assert_kind_of String, approve(only: asked)
    assert_equal [ "requested", 0 ], [ asked.reload.status, asked.payouts.count ]

    tick
    assert_equal [ 1, 1 ], [ Payouts::List.due_count(t(SUNDAY)), StaffWork.send(:to_approve, t(SUNDAY)) ]
    assert_equal [ 5000 ], approve
    assert_equal "paid", asked.reload.status
  end

  test "while one coach waits the others in the list are paid, and only they are counted" do
    waiting = withdraw
    withdraw(daniel)
    assert_equal [ [ "Daniel Reyes", nil, nil, false ], [ "Mei Tan", "Waits", nil, true ] ], due
    assert_equal [ [ 139_956 ], 1 ], [ list.ready.map { _1.withdrawal.amount_cents }, Payouts::List.due_count(t(SUNDAY)) ]
    assert_equal [ 139_956 ], approve
    assert_equal "requested", waiting.reload.status
  end

  test "after one payout has arrived every one goes, also with the badge taken away" do
    withdraw
    tick
    approve
    at("2026-12-14 09:00") { Admin::Verification.new(mei.reload, by: nina).take_away!("Wrong coach") }
    earn(2000)
    withdraw(mei, "2026-12-18 09:00")
    assert_equal "To be paid on Sun 20 Dec.", wallet("2026-12-18 09:00").dig(:withdraw, :paid_line)
    assert_equal [ 2000 ], approve("2026-12-20 10:00")
  end

  test "a first payout that failed is not one that went out" do
    asked = withdraw
    tick
    approve(ends: "FAILED")
    assert_equal "failed", asked.reload.status
    assert_not Payouts::IdFirst.waits?(mei)
    mei.reload.update!(id_checked_at: nil)
    assert Payouts::IdFirst.waits?(mei)
    assert_equal [ true ], due("2026-12-13 12:00").map(&:last)
    assert_kind_of String, approve("2026-12-14 12:00", only: asked)
    assert_equal 1, asked.payouts.count
  end

  test "the check taken away just before a payout is approved: it isn't made" do
    withdraw
    tick
    withdraw(daniel)
    # The list reads the balance first, and then each coach under their lock.
    coach = mei
    @fake.define_singleton_method(:balance_cents) { super().tap { coach.reload.update!(id_checked_at: nil) } }
    assert_equal [ 139_956 ], approve
    assert_empty Payout.joins(:withdrawal).where(withdrawals: { coach_profile_id: mei.id })
  end

  test "a second withdrawal waits while the first payout hasn't arrived and the check was taken away" do
    withdraw
    tick
    approve(ends: "PENDING")
    mei.reload.update!(id_checked_at: nil)
    earn(2000)
    withdraw(mei, "2026-12-14 09:00")
    assert_kind_of String, approve("2026-12-20 10:00")
    assert_equal 1, @fake.payouts.size
  end

  test "the check taken away between approving and sending: Airwallex is never asked, and it waits again" do
    asked = withdraw
    tick
    at(SUNDAY) { Payouts::Approve.new(staff: nina, now: Time.current).call }
    mei.reload.update!(id_checked_at: nil)
    at(SUNDAY) { perform_enqueued_jobs(only: SendPayoutJob) }
    assert_empty @fake.payouts
    assert_equal [ "requested", 5000 ], asked.reload.values_at(:status, :amount_cents)
  end

  test "a coach with the old app's mark waits too, is asked for the ID alone, and keeps the mark" do
    mei.update!(verified_at: t("2026-11-01 09:00"))
    withdraw
    assert_equal [ true ], due.map(&:last)
    assert_equal [ "Send a picture of your ID", "HiCoach checks it before your first payout." ], id_row.values_at(:title, :line)
    assert_nil Coach::GetChecked.for(mei)
    tick
    assert_nil id_row
    assert mei.verified?
    assert_equal [ 5000 ], approve
  end

  test "a changed bank account and a hold wait beside the ID, and each has to end" do
    asked = withdraw
    at("2026-12-12 09:00") { Coach::SaveBankAccount.new(mei, bank: "uob", account_number: "1234567890", account_name: "Mei Tan", now: Time.current).call }
    asked.update!(held_at: t(SATURDAY), held_reason: "Asking", held_by: nina)
    assert_equal [ [ "Mei Tan", "On hold", true ] ], due.map { [ _1[0], _1[1], _1[3] ] }
    assert_match "new bank account", due.sole[2]
    assert_match "can be paid on Sun 20 Dec, once HiCoach has checked your ID.", wallet.dig(:bank_account, :line)
    tick
    assert_equal false, due.sole.last
    assert_kind_of String, approve
    assert_kind_of String, approve("2026-12-20 10:00")
    asked.update!(held_at: nil, held_reason: nil, held_by: nil)
    assert_equal [ 5000 ], approve("2026-12-20 10:00")
  end

  test "a closed coach's payout waits, staff read whom to write to, and it goes once the ID is ticked" do
    line = at(SATURDAY) { Identity::CloseAccount.new(mei.user, now: Time.current).call.to_json }
    assert_match "is paid to your OCBC account ending 5678 once HiCoach has checked your ID.", line
    assert_match "You can't send a picture of your ID after closing, so send it first, under Settings.", line
    assert_no_match(/Sun 13 Dec/, line)

    withdraw
    unpaid = at(SATURDAY) { Coach::CloseAccount.new(mei, now: Time.current).unpaid }
    assert_equal [ [ 5000, "The first payout waits until you have checked the coach's ID. They can't sign in to send a picture, so write to them." ] ],
                 unpaid.map { [ _1.cents, _1.line ] }
    tick
    assert_empty at(SATURDAY) { Coach::CloseAccount.new(mei.reload, now: Time.current).unpaid }
    assert_equal [ 5000 ], approve
  end

  test "a removed coach's payout waits the 14 days and for the ID" do
    withdraw
    at(SATURDAY) { Admin::CoachRemovals.remove(mei, reason: "Stopped answering", by: nina, now: Time.current) }
    assert_equal [ [ "Mei Tan", "Waits", "Waits until 26 Dec 2026, 14 days after the removal", true ] ], due
    assert_equal [ [ "Mei Tan", "Waits", nil, true ] ], due("2026-12-27 10:00")
    assert_kind_of String, approve("2026-12-27 10:00")
    tick("2026-12-27 10:00")
    assert_equal [ 5000 ], approve("2026-12-27 10:00")
  end

  test "the coach reads it before withdrawing, on the withdrawal, in Wallet and on Home, and no Sunday is named" do
    before = wallet
    assert_equal "Your first payout waits until HiCoach has checked your ID. Until then no payout goes out, on any Sunday.", before[:notice]
    assert_equal({ title: "Send a picture of your ID", line: "HiCoach checks it before your first payout.", button: "Send" }, before[:id_check])
    assert_equal [ "You can withdraw now. It is paid on a Sunday, once HiCoach has checked your ID.",
                   "To be paid on a Sunday, once HiCoach has checked your ID." ], before[:withdraw].values_at(:line, :paid_line)
    assert_equal "Send a picture of your ID. Your first payout waits until HiCoach has checked it.", home[:failed_line]

    withdraw
    after = wallet
    assert_equal [ WAITS, "S$50 waits until HiCoach has checked your ID." ], [ after[:withdrawals].sole[:line], after.dig(:on_the_way, :line) ]
    assert_equal "Send a picture of your ID. Your first payout waits until HiCoach has checked it.", home[:failed_line]
    assert_no_match(/\bSun \d/, after.values_at(:notice, :on_the_way, :withdrawals, :bank_account).to_json + after[:withdraw][:line])

    tick
    after = wallet
    assert_equal [ "To be paid on Sun 13 Dec", nil, nil, nil ], [ after[:withdrawals].sole[:line], after[:notice], after[:id_check], home[:failed_line] ]
  end

  test "with nothing to be paid Home says nothing about it" do
    CoachEarning.where(coach_profile: mei).delete_all
    assert_nil home[:failed_line]
  end

  test "where payments are off nobody waits" do
    withdraw
    Payments.gateway = nil
    assert_not Payouts::IdFirst.waits?(mei)
    assert_equal Coach::Wallet::NOTICE, wallet[:notice]
  end
end
