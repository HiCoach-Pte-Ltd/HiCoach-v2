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
    ask(@kim, "2027-01-08 11:00") # before the time it went back to: HiCoach's records still have it
    travel 1.hour
    @back_to = Time.current
  end

  test "each lost payment is named with what to do, and a second run leaves out what was put right" do
    hold, charge, waits = held(@ann), taken(@ben, 6000), @bank.create_payment(customer_id: "cus_gone", amount_cents: 16_000, order_id: "package-#{SecureRandom.uuid}")
    @bank.refund_in_web_app(charge, 1000)
    @bank.release(held(@dan))
    @bank.create_payment(customer_id: nil, amount_cents: 500, order_id: "shop-1")
    ask(@ann, "2027-01-08 11:00") # known: HiCoach has it
    travel 61.minutes

    said = list
    assert_equal 5, said.size, said.join("\n")
    assert_equal "CANCEL IT: S$80.00 is held on the card. Payment #{hold}, 5 Jan 10:00, for a lesson. Student: admin.hicoach.app/students/#{@ann.id}", said[0]
    assert_equal "GIVE BACK S$50.00: it was taken. Payment #{charge}, 5 Jan 10:00, for a lesson. Student: admin.hicoach.app/students/#{@ben.id}", said[1]
    assert_equal "LOOK AT IT: nothing is held or taken of S$160.00. Cancel it if Airwallex lets you, or leave it. Payment #{waits}, 5 Jan 10:00, for a package. The student isn't in HiCoach any more.", said[2]
    assert_equal "1 more that HiCoach didn't make. Leave them, and tell Claude.", said[3]
    assert_match(/\ANOT YET: 2 to put right.* 3 named\.\z/, said[4])

    @bank.release(hold)
    @bank.refund_in_web_app(charge, 5000)
    assert_match(/\ANothing is left to put right.* 1 named\.\z/, list.last) # what Airwallex offers no button for doesn't stop the night
    @bank.release(waits)
    assert_equal [ "1 more that HiCoach didn't make. Leave them, and tell Claude.", "Nothing is left to put right at Airwallex. 0 named." ], list
  end

  test "a payment that may still be finished holds the jobs back for an hour" do
    @bank.create_payment(customer_id: @ann.airwallex_customer_id, amount_cents: 8000, order_id: "lesson-#{SecureRandom.uuid}")
    travel 59.minutes
    assert_match(/\AWAIT: S\$80.00, not finished yet/, list.first)
    assert_match(/\ANOT YET: 1 .* 1 named\.\z/, list.last)
    travel 1.minute
    assert_match(/\ALOOK AT IT: /, list.first)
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

    first, second, gone, last = list
    assert_equal "HOLD BACK every payout to this coach until Claude has entered this one: S$76.12 was sent already. One waits now at admin.hicoach.app/payouts. " \
                 "Transfer #{@bank.payouts.keys.first}, 5 Jan 10:00. Coach: admin.hicoach.app/coaches/#{@mia.id}", first
    assert_match(/\AHOLD BACK every payout to this coach .*S\$76.13/, second)
    assert_match(/\AHOLD BACK every payout to this coach .*S\$9.00 .*isn't in HiCoach any more: Airwallex shows the name\.\z/, gone)
    assert_match(/\AThe payments are right. Hold back every payout/, last)
  end

  # Kim's lesson from before, as if paid with Ben's card, which holds.
  def charged_here = CardPayment.find_by!(payer: @kim).tap { _1.update_columns(intent_id: taken(@ben), status: "charged", charged_cents: 8000) }

  def back_to_card(paid, cents, by: nil)
    @bank.create_refund(paid.intent_id, amount_cents: cents, request_id: by || SecureRandom.uuid).id.tap { @bank.refund_becomes(_1, "ACCEPTED") }
  end

  test "money that went back to a card for a payment HiCoach still has is named, until HiCoach knows it" do
    payment = charged_here
    before = back_to_card(payment, 500)
    travel 1.hour
    @back_to = Time.current
    known = payment.card_refunds.create!(amount_cents: 700)
    back_to_card(payment, 700, by: known.request_id) # HiCoach asked for it before, and it went in the lost hours
    lost = back_to_card(payment, 3000)
    by_hand = @bank.refund_in_web_app(payment.intent_id, 1000)
    @bank.refund_becomes(back_to_card(payment, 100), "FAILED")
    gone = taken(@ann)
    @bank.refund_in_web_app(gone, 8000) # GIVE BACK, done
    travel 11.minutes

    said = list
    assert_equal 3, said.size, said.join("\n")
    assert_equal "MAKE KNOWN: S$30.00 went back to the student, and HiCoach doesn't know it. Refund #{lost}, 5 Jan 11:00, sent by HiCoach. " \
                 "Payment #{payment.intent_id}, for a lesson. Lesson: admin.hicoach.app/lessons/#{payment.lesson_id}. Student: admin.hicoach.app/students/#{@kim.id}", said[0]
    assert_match(/\AMAKE KNOWN: S\$10.00 .*#{by_hand}, 5 Jan 11:00, made in Airwallex's web app\./, said[1])
    assert_equal "The payments are right. Make the 2 refunds known in HiCoach before the jobs are on. 2 named.", said[2]
    assert_no_match(/#{before}/, said.join)

    # Done again, HiCoach's own refund is the same money: it isn't sent, and waits for staff.
    again = payment.card_refunds.create!(amount_cents: 3000)
    assert_match(/\AMAKE KNOWN: S\$10.00 /, list.first)
    assert_match(/Make the refund known .* 1 named\.\z/, list.last)
    CardRefundsJob.perform_now
    assert_equal "failed", again.reload.status
    assert_equal 6, @bank.refunds.size # nothing new was sent

    Disagreement.create!(lesson: payment.lesson, side: "student", opened_by: @kim, opened_at: Time.current, reason: "It ended early.", by_hand_refund_ids: [ by_hand ])
    assert_equal "Nothing is left to put right at Airwallex. 0 named.", list.sole
  end

  test "a payment HiCoach only holds here says to decide nothing about it before the jobs have charged it" do
    payment = charged_here
    back_to_card(payment, 4000)
    payment.update_columns(status: "held", charged_cents: nil)
    travel 11.minutes
    assert_match(/\AMAKE KNOWN: S\$40.00 .*students\/#{@kim.id}\. HiCoach hasn't charged it here yet: decide nothing about it before the jobs have\z/, list.first)
  end

  test "a refund settled by hand before the lost hours doesn't hide another one of the same amount" do
    payment = charged_here
    payment.card_refunds.create!(amount_cents: 3000, status: "failed", settled_at: 1.minute.ago, settled_by: @kim, settled_note: "Paid", hicoach_paid_cents: 3000, created_at: 1.hour.ago)
    back_to_card(payment, 3000)
    travel 11.minutes
    assert_match(/\AMAKE KNOWN: S\$30.00 /, list.first)
  end

  test "package credit paid back in the lost hours names the coach, whose removal is to be done again" do
    intent = taken(@ann, 40_000)
    package = Package.create!(coach_profile: @mia, sport: sports(:tennis), hours: 5, price_cents: 40_000, payout: "per_lesson", expiry_weeks: 26)
    package = PackagePurchase.create!(package: package, coach_profile: @mia, payer: @ann, sport: sports(:tennis), hours: 5, price_cents: 40_000, charged_cents: 40_000,
                                      payout: "per_lesson", expiry_weeks: 26, status: "paid", intent_id: intent)
    back_to_card(package, 37_000)
    travel 11.minutes
    assert_match(/\AMAKE KNOWN: S\$370.00 .*for a package\. Coach: admin.hicoach.app\/coaches\/#{@mia.id}\./, list.first)
  end

  test "a payout of another amount that waits for the same coach is held back too" do
    @bank.send_payout(recipient_id: @mia.bank_accounts.current.first.recipient_id, amount_cents: 7612, request_id: "lost", reference: "HiCoach payout")
    @mia.withdrawals.create!(amount_cents: 12_612, requested_at: Time.current, paid_on: Date.current)
    assert_match(/\AHOLD BACK every payout to this coach .*One waits now/, list.first)
  end

  test "a payout to a coach's bank account from before the time typed says so, though its reference was changed" do
    transfer = @bank.send_payout(recipient_id: @mia.bank_accounts.current.first.recipient_id, amount_cents: 7612, request_id: "lost", reference: "HICOACH PAYOUT").id
    @bank.send_payout(recipient_id: "ben_1", amount_cents: 500, request_id: "rent", reference: "RENT") # not to a coach
    travel 3.hours
    @back_to = Time.current - 20.minutes

    said = list
    assert_equal 2, said.size, said.join("\n")
    assert_match(/\ATOO EARLY: S\$76.12 .*#{transfer}/, said[0])
  end

  test "a payment or payout from before the time typed says that the time may be wrong, and never what to give back" do
    charge = taken(@ann)
    @bank.create_payment(customer_id: nil, amount_cents: 700, order_id: "lesson-#{SecureRandom.uuid}") # nothing held or taken: no sign of a wrong time
    transfer = @bank.send_payout(recipient_id: "ben_1", amount_cents: 7612, request_id: "lost", reference: "HiCoach payout").id
    travel 3.hours
    @back_to = Time.current - 20.minutes

    said = list
    assert_equal 3, said.size, said.join("\n")
    assert_match(/\ATOO EARLY: S\$80.00 .*#{charge}/, said[0])
    assert_match(/\ATOO EARLY: S\$76.12 .*#{transfer}/, said[1])
    assert_match(/\ANOT YET: 2 from before the time you typed. Is that time right\?.*tell Claude.* 2 named\.\z/, said[2])
    assert_no_match(/GIVE BACK|HOLD BACK|CANCEL IT/, said.join)
  end

  test "the task takes Singapore's time, and half a list is never shown as the whole" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("airwallex:lost_hours")
    run = lambda do |back_to|
      Rake::Task["airwallex:lost_hours"].reenable
      ENV["BACK_TO"] = back_to
      capture_io do
        Rake::Task["airwallex:lost_hours"].invoke
      rescue SystemExit => e
        $stderr.puts "stopped #{e.status}"
      end.join
    ensure
      ENV.delete("BACK_TO")
    end
    hold = held(@ann)
    travel 11.minutes
    assert_match(/since 5 Jan 2027 10:00, Singapore time.*\n.*#{hold}/, run.("2027-01-05 10:00"))
    # One made in the minutes before can be forgotten too.
    assert_match(/#{hold}/, run.("2027-01-05 10:09"))
    assert_match(/TOO EARLY: .*#{hold}/, run.("2027-01-05 10:11"))
    assert_match(/BACK_TO must be a time.*stopped 1/m, run.("yesterday"))
    @bank.down = true
    assert_match(/The list isn't whole, so don't use it.*stopped 1/m, run.("2027-01-05 10:00"))
  end
end
