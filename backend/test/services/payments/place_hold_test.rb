require "test_helper"

class PaymentsPlaceHoldTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)

  # Sarah Koh's own one-hour lesson with Daniel at S$80, three days on unless said otherwise.
  def lesson(starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  def place(lesson, **options) = Payments::PlaceHold.new(lesson, now: now, **options).call

  # Runs the block with what it logs also kept in @log.
  def logged
    @log = StringIO.new
    extra = ActiveSupport::Logger.new(@log)
    Rails.logger.broadcast_to(extra)
    yield
  ensure
    Rails.logger.stop_broadcasting_to(extra)
  end

  test "a hold is due from 6 days before the lesson until it starts, for the part paid by card" do
    with_payments do
      assert Payments::PlaceHold.due?(lesson, now)
      assert Payments::PlaceHold.due?(lesson(starts_at: t("2026-12-18 08:45")), now)
      assert_not Payments::PlaceHold.due?(lesson(starts_at: t("2026-12-18 08:46")), now)
      assert_not Payments::PlaceHold.due?(lesson(starts_at: t("2026-12-12 08:00")), now)
      assert_not Payments::PlaceHold.due?(lesson(starts_at: t("2026-12-14 10:00"), reserved_credit_minutes: 60), now)
    end
    assert_not Payments::PlaceHold.due?(lesson(starts_at: t("2026-12-16 10:00")), now)
  end

  test "the card part is held on the payer's saved card, once" do
    card = give_card(sarah)
    booked = lesson
    with_payments do |fake|
      payment = place(booked)
      assert_equal [ "held", 8000, now ], [ payment.status, payment.amount_cents, payment.held_at ]
      assert_equal [ sarah, card, booked ], [ payment.payer, payment.payment_card, payment.lesson ]
      assert_equal [ [ payment.intent_id, 8000 ] ], fake.held

      assert_equal payment, place(booked)
      assert_equal 1, fake.held.size
      assert_equal 1, CardPayment.count
    end
  end

  test "credits reserved for part of the lesson leave the rest for the card" do
    give_card(sarah)
    with_payments do |fake|
      payment = place(lesson(reserved_credit_minutes: 30))
      assert_equal 4000, payment.amount_cents
      assert_equal [ 4000 ], fake.held.map(&:last)
    end
  end

  test "a declined card is recorded as failed with Airwallex's reason" do
    give_card(sarah)
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      payment = place(lesson)
      assert_equal [ "failed", "issuer_declined", now ], [ payment.status, payment.failure_code, payment.settled_at ]
      assert_empty fake.held
    end
  end

  test "a bank that wants the student's approval leaves the hold waiting for it" do
    give_card(sarah)
    with_payments do |fake|
      fake.needs_action = true
      assert_equal "needs_action", place(lesson).status
      assert_empty fake.held
    end
  end

  test "when Airwallex can't be reached the record waits, and the next call carries on with it" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.down = true
      error = assert_raises(Payments::Unavailable) { logged { place(booked) } }
      assert_includes @log.string, "PlaceHold: hold for lesson #{booked.id} not placed: #{error.message}"
      waiting = CardPayment.sole
      assert_equal [ "starting", nil ], [ waiting.status, waiting.intent_id ]

      fake.down = false
      payment = place(booked)
      assert_equal waiting, payment
      assert_equal "held", payment.status
      assert_equal 1, fake.held.size
    end
  end

  test "a payment Airwallex already holds is not asked for again" do
    card = give_card(sarah)
    booked = lesson
    with_payments do |fake|
      id = fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 8000, order_id: "lesson-x")
      fake.confirm_hold(id, customer_id: sarah.airwallex_customer_id, consent_id: card.consent_id)
      CardPayment.create!(lesson: booked, payer: sarah, payment_card: card, amount_cents: 8000, status: "starting", intent_id: id)

      payment = place(booked)
      assert_equal [ "held", id ], [ payment.status, payment.intent_id ]
      assert_equal [ [ id, 8000 ] ], fake.held
    end
  end

  # The server is gone in that moment: nothing after it runs, and nothing rescues it.
  class Killed < Exception; end # rubocop:disable Lint/InheritException

  test "a server that stops as Airwallex holds the money leaves a payment the next call finds" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      confirm = fake.method(:confirm_hold)
      stops = ->(*args, **options) { confirm.call(*args, **options) && raise(Killed) }
      fake.stub(:confirm_hold, stops) { assert_raises(Killed) { place(booked) } }
      assert_equal [ [ "starting", fake.held.sole.first ] ], CardPayment.pluck(:status, :intent_id)

      assert_equal "held", place(booked).status
      assert_equal [ 1, 1 ], [ fake.held.size, CardPayment.count ]
    end
  end

  test "a server that stops as the bank asks for the student's approval: the next call says so, and doesn't ask again" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      confirm = fake.method(:confirm_hold)
      stops = ->(*args, **options) { confirm.call(*args, **options) && raise(Killed) }
      fake.stub(:confirm_hold, stops) { assert_raises(Killed) { place(booked) } }
      assert_equal "starting", CardPayment.sole.status

      refuses = ->(*, **) { raise Payments::Unavailable, "it already waits for the customer" }
      fake.stub(:confirm_hold, refuses) { travel_to(t("2026-12-14 09:00")) { CardHoldsJob.perform_now } }
      assert_equal "needs_action", CardPayment.sole.status
      assert_equal [ booked.id ], Notification.where(user: sarah, kind: "lesson_needs_approval").pluck(:lesson_id)
    end
  end

  test "a card that has expired since booking is still tried, and no card at all means no hold" do
    with_payments do |fake|
      assert_nil place(lesson)
      assert_equal 0, CardPayment.count

      give_card(sarah, expiry_month: 11, expiry_year: 2026)
      # Read afresh, so its payer is Sarah as she is now.
      later = Lesson.find(lesson(starts_at: t("2026-12-16 10:00")).id)
      assert_equal "held", place(later).status
      assert_equal 1, fake.held.size
    end
  end

  test "a new student's card is held when they confirm a lesson link" do
    card = give_card(users(:marcus))
    with_payments do
      payment = place(lesson, payer: users(:marcus))
      assert_equal [ "held", users(:marcus), card ], [ payment.status, payment.payer, payment.payment_card ]
    end
  end

  test "releasing a hold cancels it at Airwallex and takes nothing; twice changes nothing" do
    give_card(sarah)
    with_payments do |fake|
      payment = place(lesson)
      later = now + 2.hours
      Payments::ReleaseHold.new(payment, now: later).call
      assert_equal [ "released", later ], [ payment.reload.status, payment.settled_at ]
      assert_equal [ payment.intent_id ], fake.released
      assert_empty fake.held

      Payments::ReleaseHold.new(payment, now: later + 1.hour).call
      assert_equal [ payment.intent_id ], fake.released
      assert_equal later, payment.reload.settled_at
    end
  end

  test "a hold that can't be released yet stays held" do
    give_card(sarah)
    with_payments do |fake|
      payment = place(lesson)
      fake.down = true
      assert_raises(Payments::Unavailable) { Payments::ReleaseHold.new(payment, now: now).call }
      assert_equal "held", payment.reload.status
    end
  end

  test "once released, a lesson can be held again" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      first = place(booked)
      Payments::ReleaseHold.new(first, now: now).call
      second = place(booked)
      assert_not_equal first, second
      assert_equal "held", second.status
      assert_equal [ [ second.intent_id, 8000 ] ], fake.held
    end
  end
end
