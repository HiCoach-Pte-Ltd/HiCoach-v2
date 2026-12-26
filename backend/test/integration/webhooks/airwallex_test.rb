require "test_helper"
require "minitest/mock"

# Airwallex's messages to HiCoach (spec, "Airwallex's messages to HiCoach"): only a signed message
# is read, and what it says is then asked of Airwallex itself.
class AirwallexWebhookTest < ActionDispatch::IntegrationTest
  include IdsChecked
  SECRET = "whsec_for_tests".freeze

  def sarah = users(:sarah_koh)
  def now = t("2026-12-12 08:45")

  # Sarah Koh's lesson on Tue 15 Dec with its payment, as PlaceHold leaves it.
  def payment_for_lesson
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    Payments::PlaceHold.new(lesson, now: now).call
  end

  def event(name, id) = { id: "evt_#{SecureRandom.hex(4)}", name: name, data: { object: { id: id } }, created_at: now.iso8601 }

  # Sends a message the way Airwallex does: signed with the address's secret over timestamp + body.
  def deliver(message, signed_with: SECRET, at: now, sent_at: at, stamp: (sent_at.to_f * 1000).to_i.to_s)
    body = message.is_a?(String) ? message : message.to_json
    signature = OpenSSL::HMAC.hexdigest("SHA256", signed_with, stamp + body)
    Payments::Webhook.stub(:secret, SECRET) do
      travel_to(at) do
        post "/webhooks/airwallex", params: body,
                                    headers: { "CONTENT_TYPE" => "application/json", "x-timestamp" => stamp, "x-signature" => signature }
      end
    end
    response.status
  end

  test "the address isn't there without the message secret, or while payments are off" do
    with_payments do
      post "/webhooks/airwallex", params: "{}", headers: { "CONTENT_TYPE" => "application/json" }
      assert_response :not_found
    end
    assert_equal 404, deliver(event("payment_intent.cancelled", "int_1"))
  end

  test "a dispute is recorded and comes off the coach's wallet" do
    give_card(sarah)
    with_payments do |fake|
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
      Payments::PlaceHold.new(lesson, now: t("2026-12-05 10:00")).call
      payment = Payments::Charge.new(lesson, now: t("2026-12-08 11:02")).call
      lesson.update!(status: "completed")
      fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)

      assert_equal 200, deliver(event("payment_dispute.requires_response", "dst_1"))
      assert_equal 200, deliver(event("payment_dispute.requires_response", "dst_1"))
      dispute = CardDispute.sole
      assert_equal [ payment, "CHARGEBACK", 8000 ], [ dispute.card_payment, dispute.stage, dispute.amount_cents ]
      assert_equal [ -8000 ], dispute.coach_earnings.pluck(:amount_cents)

      # A dispute Airwallex can't be asked about just now is sent again.
      fake.down = true
      assert_equal 503, deliver(event("payment_dispute.won", "dst_1"))
    end
  end

  test "a payout's message has Airwallex asked where the transfer stands, whatever the message says" do
    with_payments do |fake|
      Coach::Withdraw.new(coach_profiles(:daniel), now: now).call
      StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true)
      payout = Payouts::Approve.new(staff: users(:lisa), now: t("2026-12-13 10:00")).call.sole
      transfer = ->(name, **data) { { id: "evt_#{SecureRandom.hex(4)}", name: name, data: data } }

      # The transfer was made, but its answer never reached HiCoach: the message's request finds it.
      fake.lose_answer = true
      assert_raises(Payments::Unavailable) { Payouts::Send.new(payout, now: now).call }
      made = fake.payouts.keys.sole
      assert_equal 200, deliver(transfer.call("payout.transfer.scheduled", id: made, request_id: payout.request_id, status: "SCHEDULED"))
      assert_equal [ "sent", made ], payout.reload.values_at(:status, :airwallex_id)

      # A message saying it failed, when Airwallex says it is paid.
      fake.payout_becomes(made, "PAID")
      assert_equal 200, deliver(transfer.call("payout.transfer.failed", id: made, status: "FAILED"))
      assert_equal 200, deliver(transfer.call("payout.transfer.failed", id: made, status: "FAILED"))
      assert_equal %w[paid paid], [ payout.reload.status, payout.withdrawal.status ]
      assert_equal 1, Notification.where(kind: "payout_paid").count

      # A transfer HiCoach didn't make is left alone; one Airwallex can't be asked about is sent again.
      assert_equal 200, deliver(transfer.call("payout.transfer.paid", id: "tfr_someone_elses", request_id: "not-ours"))
      assert_equal 200, deliver(transfer.call("payout.transfer.paid"))
      fake.down = true
      assert_equal 503, deliver(transfer.call("payout.transfer.failed", id: made))
      assert_equal "paid", payout.reload.status
    end
  end

  # Airwallex's page: what a message is about is under data.object. No real message about a transfer has been seen, so both are read.
  { "under data.object" => ->(transfer) { { object: transfer } }, "as the data itself" => ->(transfer) { transfer } }.each do |where, data|
    test "a payout the coach's bank sends back weeks after it was paid, with the transfer #{where}: it reads as failed, and the coach is told" do
      with_payments do |fake|
        Coach::Withdraw.new(coach_profiles(:daniel), now: now).call
        StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true)
        payout = Payouts::Approve.new(staff: users(:lisa), now: t("2026-12-13 10:00")).call.sole
        Payouts::Send.new(payout, now: now).call
        made = payout.reload.airwallex_id
        fake.payout_becomes(made, "PAID")
        assert_equal 200, deliver({ id: "evt_1", name: "payout.transfer.paid", data: data.(id: made, request_id: payout.request_id, status: "PAID") })
        assert_equal "paid", payout.reload.status

        travel 3.weeks
        fake.payout_becomes(made, "FAILED", failure_reason: "90701: Account closed")
        PayoutsJob.perform_now
        assert_equal "paid", payout.reload.status, "HiCoach stopped asking after 3 days"
        assert_equal 200, deliver({ id: "evt_2", name: "payout.transfer.failed", data: data.(id: made, request_id: payout.request_id, status: "FAILED") }, at: Time.current)
        assert_equal [ "failed", "failed", "90701: Account closed" ], [ payout.reload.status, payout.withdrawal.status, payout.failure_reason ]
        assert_equal 1, Notification.where(kind: "payout_failed").count
      end
    end
  end

  test "a message that isn't Airwallex's is refused and changes nothing" do
    give_card(sarah)
    with_payments do |fake|
      payment = payment_for_lesson
      fake.intent_becomes(payment.intent_id, "CANCELLED")
      message = event("payment_intent.cancelled", payment.intent_id)

      assert_equal 400, deliver(message, signed_with: "someone-elses-secret")
      assert_equal 400, deliver(message, sent_at: now - 6.minutes)
      assert_equal 400, deliver(message, sent_at: now + 6.minutes)
      assert_equal 400, deliver(message, stamp: "yesterday")
      assert_equal 400, deliver("this is not an event")
      assert_equal 400, deliver([ 1, 2 ].to_json)
      assert_equal "held", payment.reload.status
    end
  end

  test "a hold Airwallex has dropped is recorded as released, and the holds check places a new one" do
    give_card(sarah)
    with_payments do |fake|
      payment = payment_for_lesson
      fake.intent_becomes(payment.intent_id, "CANCELLED")

      assert_equal 200, deliver(event("payment_intent.cancelled", payment.intent_id))
      assert_equal [ "released", now ], [ payment.reload.status, payment.settled_at ]

      travel_to(now + 5.minutes) { CardHoldsJob.perform_now }
      assert_equal %w[held released], payment.lesson.card_payments.pluck(:status).sort
      assert_equal "confirmed", payment.lesson.reload.status
    end
  end

  test "an approval the bank has since given is recorded as held" do
    give_card(sarah)
    with_payments do |fake|
      fake.needs_action = true
      payment = payment_for_lesson
      assert_equal "needs_action", payment.status
      fake.intent_becomes(payment.intent_id, "REQUIRES_CAPTURE")

      assert_equal 200, deliver(event("payment_intent.requires_capture", payment.intent_id))
      assert_equal [ "held", now ], [ payment.reload.status, payment.held_at ]
    end
  end

  test "a message about a package payment the bank approved takes the money and gives the credit" do
    with_payments do |fake|
      package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 95_500)
      link = PackageLink.create!(coach_profile: coach_profiles(:daniel), package: package)
      intent_id = Packages::Buy.new(link, sarah, now: now).start.fetch(:intent_id)

      # Not approved yet: nothing changes.
      assert_equal 200, deliver(event("payment_intent.requires_capture", intent_id))
      assert_equal "starting", PackagePurchase.sole.status

      # Sarah's bank approves, and she closes the page before it finishes.
      fake.approve(intent_id)
      message = event("payment_intent.requires_capture", intent_id)
      assert_equal [ 200, 200 ], [ deliver(message), deliver(message) ]
      assert_equal [ "paid", now, 95_500 ], PackagePurchase.sole.attributes.values_at("status", "paid_at", "charged_cents")
      assert_equal [ [ intent_id, 95_500 ] ], fake.captured
      assert_equal [ 600 ], CreditBatch.where(payer: sarah, package_purchase: PackagePurchase.sole).pluck(:minutes)
    end
  end

  test "only what Airwallex itself says is believed, whatever the message is called" do
    give_card(sarah)
    with_payments do |fake|
      payment = payment_for_lesson
      # The message says cancelled; Airwallex says it is still held.
      assert_equal 200, deliver(event("payment_intent.cancelled", payment.intent_id))
      assert_equal "held", payment.reload.status
      assert_empty fake.released
    end
  end

  test "the same message twice, one about a payment HiCoach doesn't know, and other kinds are answered and ignored" do
    give_card(sarah)
    with_payments do |fake|
      payment = payment_for_lesson
      fake.intent_becomes(payment.intent_id, "CANCELLED")
      message = event("payment_intent.cancelled", payment.intent_id)
      assert_equal [ 200, 200 ], [ deliver(message), deliver(message) ]
      assert_equal "released", payment.reload.status

      assert_equal 200, deliver(event("payment_intent.succeeded", "int_a_card_being_saved"))
      assert_equal 200, deliver(event("payment_attempt.settled", "att_1"))
      assert_equal 200, deliver({ name: "payment_intent.cancelled", data: {} })
      assert_equal 1, CardPayment.count
    end
  end

  test "when Airwallex can't be asked the message is answered 503, so it is sent again" do
    give_card(sarah)
    with_payments do |fake|
      payment = payment_for_lesson
      fake.intent_becomes(payment.intent_id, "CANCELLED")
      message = event("payment_intent.cancelled", payment.intent_id)

      fake.down = true
      assert_equal 503, deliver(message)
      assert_equal "held", payment.reload.status

      fake.down = false
      assert_equal 200, deliver(message)
      assert_equal "released", payment.reload.status
    end
  end

  test "money still held for a hold HiCoach had let go is let go at Airwallex too" do
    give_card(sarah)
    with_payments do |fake|
      payment = payment_for_lesson
      payment.update!(status: "released", settled_at: now)

      assert_equal 200, deliver(event("payment_intent.requires_capture", payment.intent_id))
      assert_equal [ payment.intent_id ], fake.released
      assert_equal "released", payment.reload.status
    end
  end

  test "a saved card whose permission has ended stops being the login's card, and they are told once" do
    card = give_card(sarah)
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"))
    told = -> { Notification.where(user: sarah, kind: "card_stopped").count }
    today = now.in_time_zone("Asia/Singapore").to_date
    with_payments do |fake|
      # Airwallex says the permission still stands: nothing changes.
      fake.consent_becomes(card.consent_id, "VERIFIED")
      assert_equal 200, deliver(event("payment_consent.disabled", card.consent_id))
      assert_equal [ card, 0 ], [ sarah.reload.usable_card(today), told.call ]

      fake.consent_becomes(card.consent_id, "DISABLED")
      assert_equal 200, deliver(event("payment_consent.disabled", card.consent_id))
      assert_equal [ "disabled", now ], [ card.reload.status, card.replaced_at ]
      assert_nil sarah.reload.usable_card(today)
      assert_equal 1, told.call

      # A message about a card HiCoach has already replaced is ignored.
      assert_equal 200, deliver(event("payment_consent.disabled", card.consent_id))
      assert_equal 200, deliver(event("payment_consent.disabled", "cst_unknown"))
      assert_equal 1, told.call
    end
  end
end
