require "test_helper"
require "rake"
require "support/bad_week"

# The list after the database went back (docs/deploy/bad-days.md): Airwallex remembers the lost hours, HiCoach doesn't.
# test/slow/set_back.rb acts the whole day out.
class LostHoursTest < ActiveSupport::TestCase
  include BadWeek

  def held(user, cents = 8000)
    id = @bank.create_payment(customer_id: user.airwallex_customer_id, amount_cents: cents, order_id: "lesson-#{SecureRandom.uuid}")
    @bank.confirm_hold(id, customer_id: user.airwallex_customer_id, consent_id: user.payment_cards.first.consent_id)
    id
  end

  def taken(user, cents = 8000) = held(user, cents).tap { @bank.capture(_1, cents) }
  def list = Payments::LostHours.new(since: @back_to, now: Time.current).call

  setup do
    held(@gil) # before the time it went back to: HiCoach's records still have it
    travel 1.hour
    @back_to = Time.current
  end

  test "each lost payment is named with what to do, and a second run leaves out what was put right" do
    hold, charge, waits = held(@ann), taken(@ben, 6000), @bank.create_payment(customer_id: "cus_gone", amount_cents: 16_000, order_id: "package-#{SecureRandom.uuid}")
    @bank.refund_in_web_app(charge, 1000)
    @bank.release(held(@dan))
    @bank.create_payment(customer_id: nil, amount_cents: 500, order_id: "shop-1")
    ask(@kim, "2027-01-08 11:00") # known: HiCoach has it
    travel 11.minutes

    said = list
    assert_equal 5, said.size, said.join("\n")
    assert_equal "CANCEL IT: S$80.00 is held on the card. Payment #{hold}, 5 Jan 10:00, for a lesson. Student: admin.hicoach.app/students/#{@ann.id}", said[0]
    assert_equal "GIVE BACK S$50.00: it was taken. Payment #{charge}, 5 Jan 10:00, for a lesson. Student: admin.hicoach.app/students/#{@ben.id}", said[1]
    assert_equal "CANCEL IT: S$160.00, nothing is held yet. Payment #{waits}, 5 Jan 10:00, for a package. The student isn't in HiCoach any more.", said[2]
    assert_equal "1 more that HiCoach didn't make. Leave them, and tell Claude.", said[3]
    assert_match(/\ANOT YET: 3 to put right.* 3 named\.\z/, said[4])

    [ hold, waits ].each { @bank.release(_1) }
    @bank.refund_in_web_app(charge, 5000)
    assert_equal [ "1 more that HiCoach didn't make. Leave them, and tell Claude.", "Nothing is left to put right at Airwallex. 0 named." ], list
  end

  test "a refund that failed gave nothing back" do
    @bank.refund_becomes(@bank.refund_in_web_app(taken(@ben), 8000), "FAILED")
    travel 11.minutes
    assert_match(/\AGIVE BACK S\$80.00/, list.first)
  end

  test "a payment made a moment ago isn't named yet, as HiCoach may be about to save it, and nor is all well" do
    hold = held(@ann)
    assert_match(/\ANOT YET: something was made in the last 10 minutes.* 0 named\.\z/, list.sole)
    travel 11.minutes
    assert_match hold, list.first
  end

  test "a payout sent in the lost hours is to be held back, also when the coach hasn't asked for it again" do
    account = @mia.bank_accounts.current.first.recipient_id
    2.times { |i| @bank.send_payout(recipient_id: account, amount_cents: 7612 + i, request_id: "lost-#{i}", reference: "HiCoach payout") }
    @bank.payout_becomes(@bank.send_payout(recipient_id: account, amount_cents: 100, request_id: "failed", reference: "HiCoach payout").id, "FAILED")
    @bank.send_payout(recipient_id: "ben_gone", amount_cents: 900, request_id: "lost-3", reference: "HiCoach payout")
    @mia.withdrawals.create!(amount_cents: 7612, requested_at: Time.current, paid_on: Date.current)

    now_, later, gone, last = list
    assert_match(/\AHOLD BACK S\$76.12: it was sent to the coach already. Hold it back now at admin.hicoach.app\/payouts. .*coaches\/#{@mia.id}\z/, now_)
    assert_match(/\AHOLD BACK S\$76.13: .*when the coach asks for it again/, later)
    assert_match(/\AHOLD BACK S\$9.00: .*isn't in HiCoach any more\.\z/, gone)
    assert_match(/\AThe payments are right. Hold back every payout/, last)
  end

  test "the task takes Singapore's time, and half a list is never shown as the whole" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("airwallex:lost_hours")
    run = lambda do |back_to|
      Rake::Task["airwallex:lost_hours"].reenable
      ENV["BACK_TO"] = back_to
      capture_io do
        Rake::Task["airwallex:lost_hours"].invoke
      rescue SystemExit => e
        warn "stopped #{e.status}"
      end.join
    ensure
      ENV.delete("BACK_TO")
    end
    hold = held(@ann)
    travel 11.minutes
    assert_match(/since 5 Jan 2027 10:00, Singapore time.*\n.*#{hold}/, run.("2027-01-05 10:00"))
    # One made in the minutes before can be forgotten too.
    assert_match(/#{hold}/, run.("2027-01-05 10:09"))
    assert_no_match(/#{hold}/, run.("2027-01-05 10:11"))
    assert_match(/BACK_TO must be a time.*stopped 1/m, run.("yesterday"))
    @bank.down = true
    assert_match(/The list isn't whole, so don't use it.*stopped 1/m, run.("2027-01-05 10:00"))
  end
end
