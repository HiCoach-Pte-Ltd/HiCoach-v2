require "test_helper"

# Sending approved payouts through Airwallex when something goes wrong on the way (spec, "Payouts
# and earnings", 9 Dec 2026). Daniel asks for his S$1,399.56 on Sat 12 Dec; staff approve the list
# on Sun 13 Dec, 10 am.
class PayoutsSendingTest < ActiveSupport::TestCase
  include IdsChecked
  include ActiveJob::TestHelper

  def saturday = t("2026-12-12 08:45")
  def sunday = t("2026-12-13 10:00")
  def daniel = coach_profiles(:daniel)
  def told(kind) = Notification.where(user: daniel.user, kind: kind).count

  # A staff member named to approve payouts.
  def approver
    user = users(:lisa)
    StaffMember.create!(email: "lisa@hicoach.app", user: user, approves_payouts: true) unless StaffMember.approves_payouts?(user)
    user
  end

  # Daniel's payout, approved and not yet sent.
  def approved
    Coach::Withdraw.new(daniel, now: saturday).call
    travel_to(sunday) { Payouts::Approve.new(staff: approver, now: Time.current).call.sole }
  end

  def send_job(payout, at: sunday) = travel_to(at) { SendPayoutJob.perform_now(payout.id) }
  def every_five_minutes(at) = travel_to(at) { PayoutsJob.perform_now }

  test "a transfer whose answer was lost is found again, and never made twice" do
    with_payments do |fake|
      payout = approved
      fake.lose_answer = true
      send_job(payout)
      assert_equal [ "starting", nil ], payout.reload.values_at(:status, :airwallex_id)
      assert_equal 1, fake.payouts.size

      fake.lose_answer = false
      # For its first two minutes a payout is left to its own job.
      every_five_minutes(sunday + 1.minute)
      assert_equal "starting", payout.reload.status
      every_five_minutes(sunday + 5.minutes)
      assert_equal [ "sent", fake.payouts.keys.sole, "SCHEDULED" ], payout.reload.values_at(:status, :airwallex_id, :airwallex_status)
      assert_equal [ 1, 10_000_000 - 139_956 ], [ fake.payouts.size, fake.balance ]

      # Sending one that is already with Airwallex does nothing.
      send_job(payout, at: sunday + 6.minutes)
      assert_equal 1, fake.payouts.size
    end
  end

  test "while Airwallex can't be reached the payout waits, and goes when it is back" do
    with_payments do |fake|
      payout = approved
      fake.down = true
      send_job(payout)
      every_five_minutes(sunday + 5.minutes)
      assert_equal %w[starting sending], [ payout.reload.status, payout.withdrawal.status ]
      assert_empty fake.payouts

      fake.down = false
      every_five_minutes(sunday + 10.minutes)
      assert_equal "sent", payout.reload.status
      assert_equal 1, fake.payouts.size
    end
  end

  test "a payout that fails is reported to staff, and the next one is sent all the same" do
    with_payments do |fake|
      bad = approved
      good = bad.dup.tap { _1.update!(request_id: SecureRandom.uuid, created_at: bad.created_at) }
      bad, good = [ bad, good ].sort_by(&:id)
      send = Payouts::Send.method(:new)
      failing = ->(payout, **with) { payout == bad ? raise(KeyError) : send.call(payout, **with) }

      reports = Payouts::Send.stub(:new, failing) { capture_error_reports(KeyError) { every_five_minutes(sunday + 5.minutes) } }
      assert_equal [ "Payout #{bad.id}" ], reports.map { _1.context[:payout_not_brought_up_to_date] }
      assert_equal [ %w[starting sent], 1 ], [ [ bad, good ].map { _1.reload.status }, fake.payouts.size ]
    end
  end

  # The list is read, then Airwallex is asked for its balance, then each payout is started: what changes while
  # Airwallex answers is seen before anything is sent.
  def approve_while(fake)
    balance = fake.balance
    fake.define_singleton_method(:balance_cents) do
      singleton_class.remove_method(:balance_cents)
      yield
      balance
    end
    Payouts::Approve.new(staff: approver, now: sunday).call
  end

  test "two staff approve the same list at the same moment: the coach is paid S$1,399.56 once" do
    with_payments do |fake|
      Coach::Withdraw.new(daniel, now: saturday).call
      first = nil
      error = assert_raises(Admin::Refused) { approve_while(fake) { first = Payouts::Approve.new(staff: approver, now: sunday).call.sole } }
      assert_equal Payouts::Approve::CHANGED, error.message
      send_job(first)
      every_five_minutes(sunday + 5.minutes)
      assert_equal [ 139_956 ], fake.payouts.values.map { _1[:amount_cents] }
    end
  end

  test "a payout held back, or a coach removed, while staff approve the list isn't sent" do
    with_payments do |fake|
      withdrawal = Coach::Withdraw.new(daniel, now: saturday).call
      hold = Payouts::Hold.new(withdrawal, by: approver, now: sunday)
      assert_raises(Admin::Refused) { approve_while(fake) { hold.hold!("Call the coach first") } }
      hold.release!
      assert_raises(Admin::Refused) { approve_while(fake) { CoachProfile.find(daniel.id).update_columns(removed_at: sunday) } }
      assert_equal [ 0, "requested" ], [ Payout.count, withdrawal.reload.status ]
    end
  end

  test "staff hold a payout back and let it go: the coach hears both, without staff's reason" do
    asked = travel_to(saturday) { Coach::Withdraw.new(daniel, now: saturday).call }
    hold = Payouts::Hold.new(asked, by: approver, now: saturday)
    sum = Copy.money(asked.amount_cents)
    news = -> { Notification.where(user: daniel.user, kind: %w[payout_held payout_released]).order(:created_at).map { [ _1.title, _1.body ] } }

    travel_to(saturday) { hold.release! }
    assert_empty news.call, "it wasn't held"
    travel_to(saturday) { hold.hold!("Two accounts with one name") }
    assert_raises(Admin::Refused) { hold.hold!("Again") }
    held = [ "Withdrawal on hold", "Your withdrawal of #{sum} is on hold while HiCoach checks it. You don't need to do anything. We tell you when it goes on." ]
    assert_equal [ held ], news.call
    travel_to(saturday + 1.hour) { hold.release! }
    assert_equal [ held, [ "Withdrawal goes on", "Your withdrawal of #{sum} is no longer on hold. To be paid on Sun 13 Dec." ] ], news.call
  end

  test "a coach whose account is switched off isn't told that staff hold a payout back, or let it go" do
    asked = travel_to(saturday) { Coach::Withdraw.new(daniel, now: saturday).call }
    daniel.user.update_columns(switched_off_at: saturday)
    travel_to(saturday) do
      hold = Payouts::Hold.new(asked.reload, by: approver, now: saturday)
      hold.hold!("Two accounts with one name")
      hold.release!
    end
    assert_empty Notification.where(user: daniel.user, kind: %w[payout_held payout_released])
  end

  test "an Airwallex balance of exactly the total is enough" do
    with_payments do |fake|
      fake.balance = 139_956
      Coach::Withdraw.new(daniel, now: saturday).call
      assert_not Payouts::List.new(now: sunday).short?
      send_job(travel_to(sunday) { Payouts::Approve.new(staff: approver, now: sunday).call.sole })
      assert_equal 0, fake.balance
    end
  end

  test "the payout goes to the coach's new bank account, also while Airwallex still has the old one" do
    with_payments do |fake|
      fake.keep_recipients = true
      daniel.bank_accounts.sole.update!(created_at: saturday - 1.year)
      changed = t("2026-12-09 10:00")   # early enough for this Sunday
      travel_to(changed) do
        Coach::SaveBankAccount.new(daniel, bank: "uob", account_number: "1234567890", account_name: "Daniel Reyes", now: changed).call
      end
      assert_equal 2, daniel.bank_accounts.count
      asked = Coach::Withdraw.new(daniel, now: saturday).call
      assert_equal "7890", Payouts::List.new(now: sunday).ready.sole.bank_account.last4
      send_job(travel_to(sunday) { Payouts::Approve.new(staff: approver, now: sunday, only: asked).call.sole })
      assert_equal [ "1234567890" ], fake.payouts.values.map { fake.recipients.fetch(_1[:recipient_id])[:account_number] }
    end
  end

  test "only staff named to approve payouts can approve, even outside the admin page" do
    with_payments do |fake|
      Coach::Withdraw.new(daniel, now: saturday).call
      [ users(:lisa), nil ].each do |staff|
        error = assert_raises(Admin::Refused) { Payouts::Approve.new(staff: staff, now: sunday).call }
        assert_includes error.message, "Only staff named to approve payouts"
      end
      # Someone named, then removed from the staff list, can't either.
      StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true, removed_at: saturday)
      assert_raises(Admin::Refused) { Payouts::Approve.new(staff: users(:lisa), now: sunday).call }
      assert_equal [ 0, 0 ], [ Payout.count, fake.payouts.size ]
    end
  end

  test "with payments off the five-minute check does nothing" do
    payout = with_payments { approved }
    every_five_minutes(sunday + 5.minutes)
    assert_equal "starting", payout.reload.status
  end

  test "a transfer Airwallex won't make fails the payout, and the coach is told once" do
    with_payments do |fake|
      payout = approved
      fake.refuse_payout = true
      send_job(payout)
      assert_equal [ "failed", "Airwallex wouldn't make the transfer (refused)", nil, sunday ],
                   payout.reload.values_at(:status, :failure_reason, :airwallex_id, :failed_at)
      assert_equal "failed", payout.withdrawal.status
      assert_empty fake.payouts

      send_job(payout, at: sunday + 1.minute)
      every_five_minutes(sunday + 5.minutes)
      assert_equal [ 1, 0 ], [ told("payout_failed"), told("payout_paid") ]
      assert_equal 1, Payouts::List.due_count(sunday + 5.minutes)
    end
  end

  test "a payout Airwallex refused is never sent by its old job once it has been sent again" do
    with_payments do |fake|
      payout = approved
      fake.refuse_payout = true
      send_job(payout)
      fake.refuse_payout = false
      again = travel_to(sunday + 1.hour) { Payouts::Approve.new(staff: approver, now: Time.current, only: payout.withdrawal).call.sole }
      [ payout, again, payout ].each { send_job(_1, at: sunday + 1.hour) }
      every_five_minutes(sunday + 2.hours)
      assert_equal [ [ again.request_id, 139_956 ] ], fake.payouts.values.map { _1.values_at(:request_id, :amount_cents) }
    end
  end

  test "a transfer Airwallex made, though it answered no, isn't made again" do
    with_payments do |fake|
      fake.define_singleton_method(:send_payout) do |**asked|
        super(**asked)
        raise Payments::PayoutRefused, "duplicate"
      end
      payout = approved
      send_job(payout)
      assert_equal [ "sent", fake.payouts.keys.sole ], payout.reload.values_at(:status, :airwallex_id)
      assert_equal 0, Payouts::List.due_count(sunday), "it isn't on the list to be sent again"
    end
  end

  # Airwallex as it answers a number it has seen before (its Transfers page, 23 Dec 2026), and with a list that is late.
  def refuses_a_used_number(fake)
    fake.define_singleton_method(:send_payout) do |**asked|
      super(**asked)
    rescue Payments::Unavailable => e
      raise unless e.code == "duplicate_request"

      http = ->(_) { Net::HTTPBadRequest.new("1.1", "400", "").tap { |r| r.define_singleton_method(:body) { { code: "request_id_duplicate" }.to_json } } }
      airwallex = Payments::Airwallex.new(client_id: "c", api_key: "k", http: http)
      airwallex.define_singleton_method(:token) { "t" }
      airwallex.send_payout(**asked)
    end
  end

  # The other try gets in while this one is between asking whether Airwallex has the payout and asking for it.
  def meanwhile(fake, &other)
    fake.define_singleton_method(:find_payout) do |request_id|
      singleton_class.remove_method(:find_payout)
      super(request_id).tap { other.call }
    end
  end

  def paid_out(fake) = fake.payouts.values.map { _1[:amount_cents] }

  test "two tries at once and a list that is late: one transfer, never failed, and the coach hears nothing" do
    with_payments do |fake|
      payout = approved
      refuses_a_used_number(fake)
      # The first try's transfer is made and its answer lost; Airwallex's list doesn't show it yet.
      fake.lose_answer = true
      send_job(payout)
      fake.lose_answer = false
      fake.stub(:find_payout, nil) { 2.times { |i| every_five_minutes(sunday + (5 * (i + 1)).minutes) } }
      assert_equal %w[starting sending], [ payout.reload.status, payout.withdrawal.status ]
      assert_equal [ 0, 0 ], [ Payouts::List.due_count(sunday), told("payout_failed") ]

      2.times { every_five_minutes(sunday + 15.minutes) }
      assert_equal [ "sent", [ 139_956 ], 0 ], [ payout.reload.status, paid_out(fake), told("payout_failed") ]
    end
  end

  test "while one try is with Airwallex another leaves the payout alone" do
    with_payments do |fake|
      payout = approved
      meanwhile(fake) { fake.stub(:find_payout, ->(_) { flunk "asked twice" }) { SendPayoutJob.perform_now(payout.id) } }
      send_job(payout)
      assert_equal [ "sent", [ 139_956 ] ], [ payout.reload.status, paid_out(fake) ]
    end
  end

  test "a try that stopped half way, with its server, is taken up again" do
    with_payments do |fake|
      payout = approved
      payout.update_columns(sending_since: sunday + 10.seconds)
      every_five_minutes(sunday + 5.minutes)
      assert_empty fake.payouts, "that try may still be with Airwallex"
      every_five_minutes(sunday + 10.minutes)
      assert_equal [ "sent", [ 139_956 ] ], [ payout.reload.status, paid_out(fake) ]
    end
  end

  # PayoutsJob reads its list once, and a long one takes minutes.
  test "a payout refused and approved again while the five-minute check worked through its list goes once" do
    with_payments do |fake|
      payout = approved
      stale = Payout.find(payout.id)
      fake.refuse_payout = true
      send_job(payout)
      fake.refuse_payout = false
      assert_equal 1, told("payout_failed")
      again = travel_to(sunday + 40.minutes) { Payouts::Approve.new(staff: approver, now: Time.current).call.sole }
      travel_to(sunday + 41.minutes) { [ stale, again ].each { Payouts::Send.new(_1, now: Time.current).call } }
      assert_equal [ [ again.request_id, 139_956 ] ], fake.payouts.values.map { _1.values_at(:request_id, :amount_cents) }
      assert_equal %w[failed sent], [ payout.reload.status, again.reload.status ]
    end
  end

  # The transfer is made, its answer is lost and Airwallex's list doesn't show it; then another refusal, such as a low
  # balance, or HiCoach removing the coach, ends the payout.
  { "a refusal" => ->(fake, _) { fake.refuse_payout = true },
    "the coach's removal" => ->(_, coach) { coach.update!(removed_at: Time.current) } }.each do |what, ends|
    test "a transfer nobody heard of, then #{what}: the payout can't be approved again under a new number" do
      with_payments do |fake|
        payout = approved
        approve = -> { Payouts::Approve.new(staff: approver, now: Time.current).call }
        fake.lose_answer = true
        send_job(payout)
        fake.lose_answer = false
        ends.call(fake, daniel)
        fake.stub(:find_payout, nil) { every_five_minutes(sunday + 5.minutes) }
        fake.refuse_payout = false
        daniel.update!(removed_at: nil)
        assert_equal [ "failed", nil ], payout.reload.values_at(:status, :airwallex_id)

        travel_to(sunday + 34.minutes) do
          assert_match(/\ACan be sent again from .+ am\. HiCoach first makes sure/, Payouts::List.new(now: Time.current).due.sole.waits_for)
          assert_equal "There is nothing to send.", assert_raises(Admin::Refused, &approve).message
        end
        assert_equal sunday + 35.minutes, payout.waits_until(sunday + 35.minutes - 1.second)
        assert_nil payout.waits_until(sunday + 35.minutes), "30 minutes after it failed"
        travel_to(sunday + 36.minutes) do
          fake.stub(:find_payout, ->(_) { raise Payments::Unavailable, "down" }) do
            assert_match(/\AAirwallex couldn't be reached to check .+ Nothing was sent/, assert_raises(Admin::Refused, &approve).message)
          end
          assert_match(/\ANothing was sent: Airwallex already had a payout to Daniel Reyes\./, assert_raises(Admin::Refused, &approve).message)
        end
        assert_equal [ [ payout.id ], "sent", "sending", [ 139_956 ] ],
                     [ Payout.pluck(:id), payout.reload.status, payout.withdrawal.reload.status, paid_out(fake) ]
      end
    end
  end

  # S$1,399.56 goes out, its answer is lost, and another no calls it failed. A student's bank then takes money back.
  { "part of it" => [ 8000, 131_956, "failed" ], "all of it" => [ 150_000, 0, "used_up" ] }.each do |much, (cents, left, stands)|
    test "a bank takes back #{much} while a payout that was made is called failed: the wallet owes that to the cent" do
      with_payments do |fake|
        payout = approved
        fake.lose_answer = true
        send_job(payout)
        fake.lose_answer = false
        fake.refuse_payout = true
        fake.stub(:find_payout, nil) { every_five_minutes(sunday + 5.minutes) }
        withdrawal = payout.withdrawal
        wallet = -> { Coach::Wallet.available_cents(daniel, sunday + 2.hours) }
        assert_equal 0, wallet.call
        CoachEarning.create!(coach_profile: daniel, amount_cents: -cents, source: "chargeback", earned_at: sunday + 10.minutes)
        Payments::Chargeback.recover(daniel, sunday + 10.minutes)
        assert_equal [ stands, left, [ cents, 139_956 ].min, [ 139_956 - cents, 0 ].min ], [ *withdrawal.reload.values_at(:status, :amount_cents, :reduced_cents), wallet.call ]

        # Airwallex's message about the transfer, twice.
        2.times { Payouts::Sync.new(payout.reload, now: sunday + 1.hour).call }
        assert_equal [ "sending", 139_956, 0, -cents ], [ *withdrawal.reload.values_at(:status, :amount_cents, :reduced_cents), wallet.call ]
        fake.payout_becomes(payout.reload.airwallex_id, "PAID")
        every_five_minutes(sunday + 2.hours)
        assert_equal [ "paid", 139_956, -cents, [ 139_956 ] ], [ *withdrawal.reload.values_at(:status, :amount_cents), wallet.call, paid_out(fake) ]
      end
    end
  end

  # Airwallex's message is lost too, and a bank has taken back more than the payout: staff have nothing to send again.
  test "a payout called failed that was made after all is found by the job alone, for 3 days" do
    with_payments do |fake|
      payout = approved
      fake.lose_answer = true
      send_job(payout)
      fake.lose_answer = false
      fake.refuse_payout = true
      fake.stub(:find_payout, nil) { every_five_minutes(sunday + 5.minutes) }
      CoachEarning.create!(coach_profile: daniel, amount_cents: -150_000, source: "chargeback", earned_at: sunday + 10.minutes)
      Payments::Chargeback.recover(daniel, sunday + 10.minutes)
      wallet = -> { Coach::Wallet.available_cents(daniel, sunday + 2.hours) }
      assert_equal [ "failed", "used_up", 139_956 - 150_000 ], [ payout.reload.status, payout.withdrawal.reload.status, wallet.call ]

      fake.payout_becomes(fake.payouts.keys.sole, "PAID")
      every_five_minutes(sunday + 3.days + 6.minutes)
      assert_equal "failed", payout.reload.status
      # After its first hour it is asked about in the first 15 minutes of each hour.
      every_five_minutes(sunday + 3.days)
      assert_equal "failed", payout.reload.status
      every_five_minutes(sunday + 3.days + 5.minutes)
      assert_equal [ "paid", "paid", 139_956, -150_000 ], [ payout.reload.status, *payout.withdrawal.reload.values_at(:status, :amount_cents), wallet.call ]
      assert_equal [ 139_956 ], paid_out(fake)
    end
  end

  # S$1,399.56 is called failed though it was made, a bank takes S$80 back, and staff send the other S$1,319.56.
  def two_payouts(fake)
    first = approved
    fake.refuse_payout = true
    send_job(first)
    CoachEarning.create!(coach_profile: daniel, amount_cents: -8000, source: "chargeback", earned_at: sunday + 10.minutes)
    Payments::Chargeback.recover(daniel, sunday + 10.minutes)
    second = travel_to(sunday + 1.hour) { Payouts::Approve.new(staff: approver, now: Time.current).call.sole }
    yield second
    fake.refuse_payout = false
    [ first, second ]
  end

  def late_transfer(fake, payout) = fake.send_payout(recipient_id: "r", amount_cents: payout.amount_cents, request_id: payout.request_id, reference: "x").id
  def heard_of(payout, at) = 2.times { Payouts::Sync.new(Payout.find(payout.id), now: at).call }
  def stands(payout) = [ *payout.withdrawal.reload.values_at(:status, :amount_cents, :reduced_cents), Coach::Wallet.available_cents(daniel, sunday + 9.days) ]

  test "two payouts called failed were both made, and the bigger one is turned back: the withdrawal is what the other one paid" do
    with_payments do |fake|
      first, second = two_payouts(fake) { send_job(_1, at: sunday + 1.hour) }
      assert_equal [ "failed", 131_956, 8000 ], stands(first).first(3)
      later = stands(first).last

      made = late_transfer(fake, first)
      heard_of(first, sunday + 2.hours)
      assert_equal [ "sending", 139_956, 0, later - 8000 ], stands(first)
      late_transfer(fake, second)
      heard_of(second, sunday + 3.hours)
      fake.payout_becomes(made, "FAILED", failure_reason: "Account closed")
      heard_of(first, sunday + 4.hours)
      assert_equal [ "sending", 131_956, 8000, later ], stands(first)
      assert_equal 0, Payouts::List.due_count(sunday + 4.hours)
    end
  end

  test "a replaced payout that turns out to be made, and is then turned back: Daniel hears only of the one sent since" do
    with_payments do |fake|
      first, second = two_payouts(fake) do |payout|
        fake.refuse_payout = false
        send_job(payout, at: sunday + 1.hour)
      end
      heard = -> { [ told("payout_failed"), told("payout_paid") ] }
      assert_equal [ 1, 0 ], heard.call, "the first one's refusal"

      made = late_transfer(fake, first)
      heard_of(first, sunday + 2.hours)
      fake.payout_becomes(made, "FAILED", failure_reason: "Account closed")
      heard_of(first, sunday + 3.hours)
      assert_equal [ "failed", "sending", [ 1, 0 ] ], [ first.reload.status, first.withdrawal.reload.status, heard.call ]

      fake.payout_becomes(second.reload.airwallex_id, "PAID")
      heard_of(second, sunday + 4.hours)
      assert_equal [ 1, 1 ], heard.call
      assert_equal second.amount_cents, Notification.find_by!(user: daniel.user, kind: "payout_paid").data["amount_cents"]
    end
  end

  test "an earlier payout was made after all, and the one sent since is turned back a week later: it isn't sent again" do
    with_payments do |fake|
      first, second = two_payouts(fake) do |payout|
        fake.refuse_payout = false
        send_job(payout, at: sunday + 1.hour)
      end
      later = stands(first).last
      made = late_transfer(fake, first)
      fake.payout_becomes(made, "PAID")
      heard_of(first, sunday + 2.hours)
      fake.payout_becomes(second.reload.airwallex_id, "PAID")
      heard_of(second, sunday + 3.hours)
      fake.payout_becomes(second.airwallex_id, "FAILED", failure_reason: "Account closed")
      heard_of(second, sunday + 7.days)

      assert_equal [ "paid", 139_956, 0, later - 8000 ], stands(first)
      assert_equal [ sunday.to_date, 0 ], [ first.withdrawal.paid_on, Payouts::List.due_count(sunday + 7.days) ]
      assert_raises(Admin::Refused) { travel_to(sunday + 7.days) { Payouts::Approve.new(staff: approver, now: Time.current).call } }
    end
  end

  # M212. S$1,399.56 and S$1,319.56 were both sent for one withdrawal, and both arrive.
  test "a withdrawal that arrived twice: the second amount is off the wallet, the coach is told once, and the next withdrawal is what is left" do
    with_payments do |fake|
      first, second = two_payouts(fake) do |payout|
        fake.refuse_payout = false
        send_job(payout, at: sunday + 1.hour)
      end
      wallet = -> { Coach::Wallet.available_cents(daniel, sunday + 9.days) }
      later = wallet.call
      fake.payout_becomes(late_transfer(fake, first), "PAID")
      heard_of(first, sunday + 2.hours)
      # The newer one is still being sent, so nothing has arrived twice.
      assert_equal [ later, 0, 0 ], [ wallet.call, first.withdrawal.reload.extra_cents, told("payout_paid") ]

      fake.payout_becomes(second.reload.airwallex_id, "PAID")
      heard_of(second, sunday + 3.hours)
      assert_equal [ later - 139_956, [ "paid", 131_956, 8000 ] ], [ wallet.call, stands(first).first(3) ]
      assert_equal [ "S$1,319.56 was paid to your #{second.bank_line}.",
                     "S$1,399.56 was paid to your #{first.bank_line} a second time. It is off your wallet, and your next earnings make it up." ].sort,
                   Notification.where(user: daniel.user, kind: "payout_paid").map { Push::Words.new(_1).message.body }.sort

      # The wallet at the time says why, and nothing can be withdrawn.
      at = sunday + 4.hours
      page = Coach::Wallet.new(daniel, now: at).call
      assert page[:available_cents].negative?
      assert_equal "You owe #{Copy.money(-page[:available_cents])} for a payment a student gets back and a withdrawal that was paid twice. " \
                   "It comes off your next earnings, and you can withdraw again once it's cleared.", page[:owed_line]
      assert_equal "Paid on Sun 13 Dec, less S$80 for a payment a student gets back, and S$1,399.56 was paid a second time", page[:withdrawals].first[:line]
      travel_to(at) { assert_raises(Requests::Refused) { Coach::Withdraw.new(daniel, now: at).call } }

      # A bank turns one of them back a week later: it is on the wallet again.
      fake.payout_becomes(second.airwallex_id, "FAILED", failure_reason: "Account closed")
      heard_of(second, sunday + 7.days)
      assert_equal [ 0, nil, "paid", 139_956, later - 8000 ], [ *first.withdrawal.reload.values_at(:extra_cents, :extra_at, :status, :amount_cents), wallet.call ]
    end
  end

  test "a withdrawal that arrived twice comes off one asked for and not sent yet, and that one says why" do
    with_payments do |fake|
      first = approved
      fake.refuse_payout = true
      send_job(first)
      fake.refuse_payout = false
      second = travel_to(sunday + 1.hour) { Payouts::Approve.new(staff: approver, now: Time.current).call.sole }
      send_job(second, at: sunday + 1.hour)
      CoachEarning.create!(coach_profile: daniel, amount_cents: 200_000, source: "package_upfront", earned_at: sunday + 90.minutes)
      asked = travel_to(sunday + 90.minutes) { Coach::Withdraw.new(daniel, now: Time.current).call }
      was = asked.amount_cents
      [ late_transfer(fake, first), second.reload.airwallex_id ].each { fake.payout_becomes(_1, "PAID") }
      heard_of(first, sunday + 2.hours)
      heard_of(second, sunday + 2.hours)
      assert_equal [ was - 139_956, 139_956 ], asked.reload.values_at(:amount_cents, :reduced_cents)
      assert_equal "a withdrawal that was paid twice", asked.reduced_for
      assert_equal 0, Coach::Wallet.available_cents(daniel, sunday + 2.hours)
    end
  end

  test "an earlier payout that was made after all counts, also with a failed one after it" do
    with_payments do |fake|
      first = approved
      fake.refuse_payout = true
      send_job(first)
      second = travel_to(sunday + 1.hour) { Payouts::Approve.new(staff: approver, now: Time.current).call.sole }
      send_job(second, at: sunday + 1.hour)
      fake.refuse_payout = false
      made = fake.send_payout(recipient_id: "r", amount_cents: 139_956, request_id: first.request_id, reference: "x")

      travel_to(sunday + 2.hours) do
        assert_raises(Admin::Refused) { Payouts::Approve.new(staff: approver, now: Time.current).call }
        assert_equal [ %w[sent failed], "sending", 0 ], [ [ first, second ].map { _1.reload.status }, first.withdrawal.reload.status, Payouts::List.due_count(Time.current) ]
      end
      fake.payout_becomes(made.id, "PAID")
      every_five_minutes(sunday + 3.hours)
      assert_equal [ "paid", "paid", [ 139_956 ] ], [ first.reload.status, first.withdrawal.reload.status, paid_out(fake) ]
    end
  end

  test "a number Airwallex calls used, with nothing to show for it after a day, is for staff to look at" do
    with_payments do |fake|
      payout = approved
      fake.define_singleton_method(:send_payout) { |**| raise Payments::Unavailable.new("used", code: "request_id_duplicate", status: 400) }
      send_job(payout)
      every_five_minutes(sunday + 23.hours)
      assert_equal "starting", payout.reload.status
      2.times { every_five_minutes(sunday + 25.hours) }
      assert_equal [ "failed", Payments::NOTHING_SHOWN, 1 ], [ *payout.reload.values_at(:status, :failure_reason), told("payout_failed") ]
      assert_equal 1, Payouts::List.due_count(sunday + 25.hours)
    end
  end

  test "a payout Airwallex made and the coach's bank turned away can be sent again at once" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      fake.payout_becomes(payout.reload.airwallex_id, "FAILED", failure_reason: "Account closed")
      every_five_minutes(sunday + 5.minutes)
      assert_equal 1, travel_to(sunday + 6.minutes) { Payouts::Approve.new(staff: approver, now: Time.current).call }.size
    end
  end

  test "a late no never overwrites a payout Airwallex has, and a late yes corrects a no" do
    with_payments do |fake|
      payout = approved
      late = Payout.find(payout.id)
      send_job(payout)
      travel_to(sunday + 1.minute) do
        Payouts::Outcome.new(late, now: Time.current).refused("Airwallex wouldn't make the transfer")
        Payouts::Outcome.new(Payout.find(payout.id), now: Time.current).not_sent("HiCoach removed the coach before this was sent")
      end
      assert_equal [ "sent", nil, "sending", 0 ], [ *payout.reload.values_at(:status, :failure_reason), payout.withdrawal.status, told("payout_failed") ]

      fake.payout_becomes(payout.airwallex_id, "PAID")
      every_five_minutes(sunday + 5.minutes)
      Payouts::Outcome.new(late, now: sunday + 6.minutes).refused("Airwallex wouldn't make the transfer")
      assert_equal [ "paid", "paid", 0 ], [ payout.reload.status, payout.withdrawal.reload.status, told("payout_failed") ]
    end
    with_payments do |fake|
      payout = Payout.sole.tap { _1.update!(status: "starting", airwallex_id: nil, paid_at: nil) }
      payout.withdrawal.update!(status: "sending")
      Payouts::Outcome.new(payout, now: sunday).refused("Airwallex wouldn't make the transfer")
      made = fake.send_payout(recipient_id: "r", amount_cents: 139_956, request_id: payout.request_id, reference: "x")
      Payouts::Outcome.new(payout, now: sunday).from(made)
      assert_equal %w[sent sending], [ payout.reload.status, payout.withdrawal.reload.status ]
    end
  end

  test "a payout goes to the bank account staff approved, whatever the coach changes before it is sent" do
    with_payments do |fake|
      fake.keep_recipients = true
      payout = approved
      travel_to(sunday + 1.minute) do
        Coach::SaveBankAccount.new(daniel, bank: "uob", account_number: "1234567890", account_name: "Daniel Reyes", now: Time.current).call
      end
      send_job(payout, at: sunday + 2.minutes)
      assert_equal [ "dbs", "4321", daniel.bank_accounts.where.not(replaced_at: nil).sole.recipient_id ],
                   [ payout.bank, payout.last4, fake.payouts.values.sole[:recipient_id] ]
    end
  end

  test "sending one payout again sends that one only, not the others on the list" do
    with_payments do |fake|
      Coach::Withdraw.new(daniel, now: saturday).call
      mei = coach_profiles(:mei)
      mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678")
      CoachEarning.create!(coach_profile: mei, amount_cents: 5000, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
      asked = Coach::Withdraw.new(mei, now: saturday).call
      send_job(travel_to(sunday) { Payouts::Approve.new(staff: approver, now: sunday, only: asked).call.sole })
      assert_equal [ [ "ben_mei", 5000 ] ], fake.payouts.values.map { _1.values_at(:recipient_id, :amount_cents) }
    end
  end

  # HiCoach's part of a promo code comes off the wallet when a renewed package pays the lesson (Packages::PayOwed).
  { "some" => [ 9_956, ": check your bank account, and HiCoach will send it again, less S$99.56 for HiCoach's part of a promo code." ],
    "all" => [ 139_956, ". It isn't sent again, because it covers HiCoach's part of a promo code." ] }.each do |much, (cents, said)|
    test "a promo code takes #{much} of a payout that then fails: the coach doesn't read that a payment went back" do
      with_payments do |fake|
        payout = approved
        CoachEarning.create!(coach_profile: daniel, source: "promo_code_returned", amount_cents: -cents, earned_at: sunday)
        fake.refuse_payout = true
        send_job(payout, at: sunday + 1.minute)
        notice = Notification.where(user: daniel.user, kind: "payout_failed").sole
        assert_equal "S$1,399.56 to your #{payout.bank_line} couldn't be paid#{said}", Push::Words.for(notice).body
      end
    end
  end

  test "a paid transfer the coach's bank turns away becomes failed, and waits to be sent again" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      fake.payout_becomes(payout.reload.airwallex_id, "PAID")
      every_five_minutes(sunday + 5.minutes)
      every_five_minutes(sunday + 10.minutes)
      assert_equal [ "paid", sunday + 5.minutes ], payout.reload.values_at(:status, :paid_at)
      assert_equal [ "paid", 0, 1 ], [ payout.withdrawal.status, Payouts::List.due_count(sunday + 10.minutes), told("payout_paid") ]

      fake.payout_becomes(payout.airwallex_id, "FAILED", failure_reason: "Returned by the beneficiary bank")
      every_five_minutes(sunday + 6.hours)
      assert_equal [ "failed", "Returned by the beneficiary bank", nil, sunday + 6.hours ],
                   payout.reload.values_at(:status, :failure_reason, :paid_at, :failed_at)
      assert_equal [ "failed", 1, 1 ], [ payout.withdrawal.status, Payouts::List.due_count(sunday + 6.hours), told("payout_failed") ]
      assert_equal 0, Coach::Wallet.available_cents(daniel, sunday + 6.hours)
    end
  end

  test "a transfer Airwallex cancels after the bank refused it keeps the bank's reason, and the coach is told once" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      fake.payout_becomes(payout.reload.airwallex_id, "FAILED", failure_reason: "90701: Account closed")
      Payouts::Sync.new(payout, now: sunday).call
      fake.payout_becomes(payout.airwallex_id, "CANCELLED")
      Payouts::Sync.new(payout, now: sunday).call
      assert_equal [ "failed", "90701: Account closed", "CANCELLED" ], payout.reload.values_at(:status, :failure_reason, :airwallex_status)
      Payouts::Sync.new(payout, now: sunday).call
      assert_equal "90701: Account closed", payout.reload.failure_reason, "asked once more"
      assert_equal 1, told("payout_failed")
    end
  end

  test "a paid transfer is asked after for three days, and a cancelled one has failed" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      fake.payout_becomes(payout.reload.airwallex_id, "PAID")
      every_five_minutes(sunday + 5.minutes)
      fake.payout_becomes(payout.airwallex_id, "CANCELLED")
      every_five_minutes(sunday + 4.days)
      assert_equal "paid", payout.reload.status

      # Airwallex's own message about it is still acted on.
      Payouts::Sync.new(payout, now: sunday + 4.days).call
      assert_equal [ "failed", "Cancelled at Airwallex", "CANCELLED" ], payout.reload.values_at(:status, :failure_reason, :airwallex_status)
    end
  end

  test "a withdrawal stays paid on the day it was paid, however often Airwallex is asked after" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      fake.payout_becomes(payout.reload.airwallex_id, "PAID")
      # Early in the morning in Singapore, when it is still the day before in UTC.
      every_five_minutes(t("2026-12-15 00:05"))
      every_five_minutes(t("2026-12-16 09:00"))
      assert_equal [ "paid", Date.new(2026, 12, 15) ], payout.withdrawal.reload.values_at(:status, :paid_on)
    end
  end

  test "a chargeback that came while the transfer was with Airwallex comes off the withdrawal when it fails" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      withdrawal = payout.withdrawal
      # A student's bank takes back S$80: the wallet goes below zero, as the transfer can't be changed.
      CoachEarning.create!(coach_profile: daniel, amount_cents: -8000, source: "chargeback", earned_at: sunday + 1.hour)
      assert_equal(-8000, Coach::Wallet.available_cents(daniel, sunday + 1.hour))

      fake.payout_becomes(payout.reload.airwallex_id, "FAILED", failure_reason: "90101: Invalid account name/number")
      Payouts::Sync.new(payout, now: sunday + 2.hours).call
      assert_equal [ "failed", 131_956, 8000 ], withdrawal.reload.values_at(:status, :amount_cents, :reduced_cents)
      assert_equal 0, Coach::Wallet.available_cents(daniel, sunday + 2.hours)

      # Sent again, it is the smaller amount.
      again = travel_to(sunday + 3.hours) { Payouts::Approve.new(staff: approver, now: Time.current, only: withdrawal).call.sole }
      assert_equal [ 131_956, "starting" ], again.values_at(:amount_cents, :status)
      assert_equal 139_956, payout.reload.amount_cents
    end
  end

  test "a chargeback bigger than the failed withdrawal uses it up: it is never sent again, and staff keep the record" do
    with_payments do |fake|
      payout = approved
      send_job(payout)
      CoachEarning.create!(coach_profile: daniel, amount_cents: -150_000, source: "chargeback", earned_at: sunday + 1.hour)
      fake.payout_becomes(payout.reload.airwallex_id, "FAILED")
      Payouts::Sync.new(payout, now: sunday + 2.hours).call

      withdrawal = payout.reload.withdrawal
      assert_equal [ "used_up", 0, 139_956 ], withdrawal.values_at(:status, :amount_cents, :reduced_cents)
      assert_equal [ "failed", 139_956 ], payout.values_at(:status, :amount_cents)
      assert_empty CoachEarning.where(withdrawal: withdrawal), "its earnings can be withdrawn again later"
      assert_not_includes Withdrawal.to_send.or(Withdrawal.unpaid), withdrawal

      assert_equal [ 0, "Couldn't be paid. It isn't sent again: the S$1,399.56 covers a payment a student gets back" ],
                   Coach::Wallet.new(daniel, now: sunday + 2.hours).withdrawals_page(1)[:withdrawals].first.values_at(:amount_cents, :line)

      # Airwallex says it again: nothing comes back to life, and nobody is told twice.
      Payouts::Sync.new(payout, now: sunday + 3.hours).call
      assert_equal "used_up", withdrawal.reload.status
      assert_equal 139_956 - 150_000, Coach::Wallet.available_cents(daniel, sunday + 2.hours)
      assert_equal 1, told("payout_failed")
    end
  end
end
