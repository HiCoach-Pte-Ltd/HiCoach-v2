require "test_helper"

class PaymentsPlaceHoldTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)

  # Sarah Koh's own one-hour lesson with Daniel at S$80, three days on unless said otherwise.
  def lesson(starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  def place(lesson, **options) = Payments::PlaceHold.new(lesson, now: now, **options).call

  # Every hold asked for in the block is answered that way.
  def refusing(fake, booked, status:, code: "any")
    no = ->(*, **) { raise Payments::Unavailable.new("refused", status: status, code: code) }
    fake.stub(:confirm_hold, no) { assert_raises(Payments::Unavailable) { place(booked) } }
  end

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

  test "a card Airwallex refuses, not one it declines, is told to staff once, and a new card puts it right" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      report = assert_error_reported(Payments::Unavailable) { refusing(fake, booked, status: 404, code: "resource_not_found") }
      assert_match(/refuses the saved card for lesson #{booked.id}.*admin.hicoach.app.students.#{sarah.id}/, report.context[:what_it_means])
      assert_no_error_reported { refusing(fake, booked, status: 404, code: "resource_not_found") }
      assert_equal [ "starting", "resource_not_found" ], [ CardPayment.sole.status, CardPayment.sole.failure_code ]

      replace_card
      assert place(booked).held?
    end
  end

  test "a right HiCoach's key lacks, or a refusal before the payment is made, sends nobody for a new card" do
    give_card(sarah)
    with_payments do |fake|
      refused = ->(status) { ->(*, **) { raise Payments::Unavailable.new("refused", status: status, code: "any") } }
      [ [ :confirm_hold, 403 ], [ :create_payment, 400 ] ].each do |step, status|
        booked = lesson
        report = assert_error_reported(Payments::Unavailable) do
          fake.stub(step, refused.(status)) { assert_raises(Payments::Unavailable) { place(booked) } }
        end
        assert_match(/not the card, for lesson #{booked.id}.*HiCoach's own access.*Ask nobody for a new card/, report.context[:what_it_means])
        booked.update!(status: "cancelled")
      end
    end
  end

  test "another reason than the one already told is told as well" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      assert_error_reported(Payments::Unavailable) { refusing(fake, booked, status: 403, code: "forbidden") }
      assert_error_reported(Payments::Unavailable) { refusing(fake, booked, status: 404, code: "resource_not_found") }
    end
  end

  test "the same card held after all keeps no reason" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      refusing(fake, booked, status: 400, code: nil)
      assert_equal "refused", CardPayment.sole.failure_code
      payment = place(booked)
      assert_equal [ "held", nil ], [ payment.status, payment.failure_code ]
    end
  end

  test "Airwallex out of reach, too busy or refusing HiCoach's key says nothing about the card, so staff aren't told of one" do
    give_card(sarah)
    with_payments do |fake|
      [ nil, 401, 408, 429, 500 ].each do |status|
        assert_no_error_reported { refusing(fake, lesson, status: status) }
      end
    end
  end

  test "a payment Airwallex already holds is not asked for again" do
    card = give_card(sarah)
    booked = lesson
    with_payments do |fake|
      id = fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 8000, order_id: "lesson-x")
      fake.confirm_hold(id, customer_id: sarah.airwallex_customer_id, consent_id: card.consent_id)
      CardPayment.create!(lesson: booked, payer: sarah, payment_card: card, amount_cents: 8000, status: "starting", intent_id: id)

      payment = fake.stub(:confirm_hold, ->(*, **) { flunk "asked for again" }) { place(booked) }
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

  # Sarah saves a new card in place of the old one, whose permission is ended (Payments::SaveCard).
  def replace_card
    sarah.payment_cards.active.update_all(status: "replaced", replaced_at: now)
    give_card(sarah)
  end

  # Holds on the old card are declined from here on.
  def only_takes(fake, card)
    confirm = fake.method(:confirm_hold)
    fake.define_singleton_method(:confirm_hold) do |id, customer_id:, consent_id:|
      next Payments::Hold.new(status: "declined", failure_code: "consent_disabled") unless consent_id == card.consent_id

      confirm.call(id, customer_id: customer_id, consent_id: consent_id)
    end
  end

  test "a card replaced before the hold was asked for: the hold goes on the new card, and the old payment is let go" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable) { place(booked) } }
      old = CardPayment.sole
      only_takes(fake, card = replace_card)

      payment = place(booked)
      assert_equal [ "held", card ], [ payment.status, payment.payment_card ]
      assert_equal [ [ payment.intent_id, 8000 ] ], fake.held
      assert_equal [ "released", "CANCELLED" ], [ old.reload.status, fake.intent(old.intent_id).status ]
      assert_equal payment, place(booked)
    end
  end

  test "a card replaced before its payment was made, and one the bank wanted to approve: the new card is asked" do
    give_card(sarah)
    first, second = lesson, lesson(starts_at: t("2026-12-15 14:00"))
    with_payments do |fake|
      fake.stub(:create_payment, ->(**) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable) { place(first) } }
      fake.needs_action = true
      assert_equal "needs_action", place(second).status
      fake.needs_action = false
      card = replace_card
      assert_equal [ [ "held", card ] ] * 2, [ first, second ].map { |each| place(each).then { [ _1.status, _1.payment_card ] } }
      assert_equal 2, fake.held.size
    end
  end

  test "money already held on the old card stays held there, whether HiCoach knew or not, and the new card isn't asked" do
    old = give_card(sarah)
    known, unknown, approved = lesson, lesson(starts_at: t("2026-12-15 14:00")), lesson(starts_at: t("2026-12-15 16:00"))
    with_payments do |fake|
      place(known)
      confirm = fake.method(:confirm_hold)
      stops = ->(*args, **options) { confirm.call(*args, **options) && raise(Killed) }
      fake.stub(:confirm_hold, stops) { assert_raises(Killed) { place(unknown) } }
      fake.needs_action = true
      fake.approve(place(approved).intent_id)
      fake.needs_action = false
      replace_card

      assert_equal [ [ "held", old ] ] * 3, [ known, unknown, approved ].map { |each| place(each).then { [ _1.status, _1.payment_card ] } }
      assert_equal [ 3, 3 ], [ fake.held.size, CardPayment.count ]
    end
  end

  test "money taken early on the old card for a lesson made longer since pays its part, and the new card is asked for the rest" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.needs_action = true
      old = place(booked)
      fake.needs_action = false
      fake.intent_becomes(old.intent_id, "SUCCEEDED")
      booked.update!(ends_at: booked.ends_at + 1.hour)
      card = replace_card

      payment = place(booked.reload)
      assert_equal [ "held", card, 8000 ], [ payment.status, payment.payment_card, payment.amount_cents ]
      assert_equal [ "credited", 60 ], [ old.reload.status, booked.reload.reserved_credit_minutes ]
    end
  end

  test "money taken early on the old card pays for the lesson, booked or still a link to confirm, and the new card isn't asked" do
    give_card(sarah)
    lessons = [ lesson, lesson(starts_at: t("2026-12-15 14:00"), status: "waiting_for_student") ]
    with_payments do |fake|
      fake.needs_action = true
      old = lessons.map { place(_1, payer: sarah) }
      fake.needs_action = false
      old.each { fake.intent_becomes(_1.intent_id, "SUCCEEDED") }
      replace_card

      assert_equal old, lessons.map { place(_1.reload, payer: sarah) }
      assert_equal [ [ "held", 8000 ] ] * 2, old.map { _1.reload.values_at(:status, :charged_cents) }
      assert_equal [ 2, 0, [] ], [ CardPayment.count, CreditBatch.where(payer: sarah, source: Payments::TakenEarly::SOURCE).count, fake.held ]
    end
  end

  test "a card replaced as two calls overlap: the one whose payment the other let go ends with the new card's hold, not with nothing" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable) { place(booked) } }
      card, first = nil, Payments::PlaceHold.new(booked, now: now)
      # Just after the first has read the old payment, the card is replaced and the second runs from start to end.
      second = -> { card ||= replace_card.tap { place(booked) } }
      old_card = first.method(:on_old_card?)
      payment = first.stub(:on_old_card?, ->(payment) { old_card.call(payment).tap { second.call } }) { first.call }
      assert_equal [ "held", card ], [ payment.status, payment.payment_card ]
      assert_equal [ %w[held released], 1 ], [ CardPayment.pluck(:status).sort, fake.held.size ]
    end
  end

  test "while the old payment can't be let go, the new card isn't asked" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable) { place(booked) } }
      replace_card
      fake.stub(:release, ->(*) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable) { place(booked) } }
      assert_equal [ 1, 0 ], [ CardPayment.count, fake.held.size ]
      assert_equal "held", place(booked).status
      assert_equal 1, fake.held.size
    end
  end

  test "a card replaced while its bank says no: the new one is asked at once" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      confirm, card = fake.method(:confirm_hold), nil
      answers = lambda do |id, **options|
        next confirm.call(id, **options) if card

        card = replace_card
        Payments::Hold.new(status: "declined", failure_code: "consent_disabled")
      end
      fake.stub(:confirm_hold, answers) do
        payment = place(booked)
        assert_equal [ "held", card ], [ payment.status, payment.payment_card ]
      end
      assert_equal %w[failed held], CardPayment.order(:created_at, :status).pluck(:status).sort
      assert_equal 1, fake.held.size
    end
  end

  test "a card replaced while its bank says no, and the new one is declined too: neither is asked again" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      asked = []
      answers = lambda do |_id, consent_id:, **|
        asked << consent_id
        replace_card if asked.one?
        Payments::Hold.new(status: "declined", failure_code: "issuer_declined")
      end
      fake.stub(:confirm_hold, answers) { assert_equal "failed", place(booked).status }
      assert_equal 2, asked.uniq.size
      assert_equal 2, asked.size
    end
  end

  test "someone who took their card away and saved no other is still asked on the old one" do
    card = give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.stub(:confirm_hold, ->(*, **) { raise Payments::Unavailable, "down" }) { assert_raises(Payments::Unavailable) { place(booked) } }
      card.update!(status: "replaced", replaced_at: now)
      assert_equal CardPayment.sole, place(booked)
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
