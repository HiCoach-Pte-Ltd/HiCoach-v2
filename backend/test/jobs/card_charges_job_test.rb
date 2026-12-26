require "test_helper"
require "fugit"

class CardChargesJobTest < ActiveJob::TestCase
  def booked_at = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)

  def lesson(starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  def run_at(time) = travel_to(t(time)) { CardChargesJob.perform_now }

  test "with payments off it does nothing" do
    ended = lesson
    run_at("2026-12-15 11:05")
    assert_equal "confirmed", ended.reload.status
  end

  test "a lesson is charged and completed once its end time has passed, not before" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      Payments::PlaceHold.new(booked, now: booked_at).call

      run_at("2026-12-15 10:59")
      assert_equal "confirmed", booked.reload.status
      assert_empty fake.captured

      run_at("2026-12-15 11:00")
      assert_equal "completed", booked.reload.status
      assert_equal [ "charged", 8000 ], [ booked.card_payments.sole.status, booked.card_payments.sole.charged_cents ]
      assert_equal 7612, daniel.coach_earnings.find_by!(lesson: booked).amount_cents

      # A later run charges nothing more.
      run_at("2026-12-15 11:05")
      assert_equal 1, fake.captured.size
      assert_equal 1, CoachEarning.where(lesson: booked).count
    end
  end

  test "while staff have stopped cards nothing is held or charged, and the next run after takes it up" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      pause = Pause.create!(reason: "Wrong amounts", cards_stopped: true, started_at: booked_at)
      travel_to(booked_at) { CardHoldsJob.perform_now }
      assert_empty booked.card_payments

      pause.update!(cards_stopped: false)
      2.times { travel_to(booked_at) { CardHoldsJob.perform_now } }
      assert_equal [ "held", 1 ], [ booked.card_payments.sole.status, fake.held.size ]

      pause.update!(cards_stopped: true)
      run_at("2026-12-15 11:05")
      assert_equal "confirmed", booked.reload.status
      assert_empty fake.captured

      pause.update!(ended_at: t("2026-12-15 18:00"))
      2.times { run_at("2026-12-15 18:05") }
      assert_equal [ "completed", 1, 1 ], [ booked.reload.status, fake.captured.size, CoachEarning.where(lesson: booked).count ]
    end
  end

  test "a lesson that fails is reported to staff and left for the next run, and the rest are charged all the same" do
    give_card(sarah)
    taught = [ lesson, lesson(starts_at: t("2026-12-15 14:00")) ]
    late = [ lesson(starts_at: t("2026-12-15 16:00")), lesson(starts_at: t("2026-12-15 18:00")) ]
    with_payments do |fake|
      [ *taught, *late ].each { Payments::PlaceHold.new(_1, now: booked_at).call }
      late.each { Lessons::CancelByStudent.new(sarah, _1, scope: "this_lesson", now: t("2026-12-15 09:00")).call }
      # Of each kind, the first the job comes to.
      bad = [ taught, late ].map { |pair| pair.min_by(&:id) }
      charge = Payments::Charge.method(:new)
      failing = ->(about, **with) { bad.include?(about) ? raise(KeyError) : charge.call(about, **with) }

      reports = Payments::Charge.stub(:new, failing) { capture_error_reports(KeyError) { run_at("2026-12-15 15:05") } }
      assert_equal [ [ "Lesson #{bad.first.id}" ], [ "Lesson #{bad.last.id}" ] ],
                   %i[lesson_not_charged cancellation_not_charged].map { |key| reports.filter_map { _1.context[key] } }
      assert_equal %w[completed confirmed], taught.map { _1.reload.status }.sort
      charged = ->(lessons) { lessons.map { _1.card_payments.sole.status }.sort }
      assert_equal [ %w[charged held] ] * 2, [ taught, late ].map(&charged)

      run_at("2026-12-15 15:10")
      assert_equal [ %w[charged charged] ] * 2, [ taught, late ].map(&charged)
      assert_equal 4, fake.captured.size, "nothing is charged twice"
    end
  end

  # Sarah's bank still wants to approve the S$80 on her old card as the lesson starts at 10, and she saves a new card
  # at 10:30 (docs/decisions-to-check.md, M118). The lesson ends owed, and the new card isn't asked by itself.
  def card_replaced_during(booked, fake)
    give_card(sarah)
    fake.needs_action = true
    payment = travel_to(booked_at) { Payments::PlaceHold.new(booked.reload, now: booked_at).call }
    fake.needs_action = false
    travel_to(t("2026-12-15 10:30")) do
      sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
      give_card(sarah)
    end
    payment
  end

  def assert_ends_owed(booked, payment, fake)
    2.times { run_at("2026-12-15 11:05") }
    assert_equal [ "completed", 8000, "needs_approval" ],
                 [ booked.reload.status, booked.unpaid_charge&.amount_cents, booked.unpaid_charge&.reason ]
    assert_equal [ [ payment ], "needs_action" ], [ booked.card_payments.to_a, payment.reload.status ]
    assert_equal [ [], [], 0 ], [ fake.held, fake.captured, CoachEarning.where(lesson: booked).count ]
  end

  test "a card replaced during the lesson, the old payment free to be let go: it ends owed, and Pay now charges the new card once" do
    booked = lesson
    with_payments do |fake|
      assert_ends_owed(booked, card_replaced_during(booked, fake), fake)

      travel_to(t("2026-12-15 12:00")) { Payments::Unpaid.pay(sarah, now: Time.current) }
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal sarah.payment_cards.active.sole, booked.card_payments.find_by!(status: "charged").payment_card
      assert_equal [ true, [ 7612 ] ], [ booked.unpaid_charge.reload.paid?, CoachEarning.where(lesson: booked).pluck(:amount_cents) ]
    end
  end

  test "a card replaced during the lesson, the old payment one Airwallex won't let go: it ends owed" do
    booked = lesson
    with_payments do |fake|
      payment = card_replaced_during(booked, fake)
      fake.stub(:release, ->(*) { raise Payments::Unavailable, "not now" }) { assert_ends_owed(booked, payment, fake) }
    end
  end

  test "a card replaced during the lesson, the money already taken on the old one: that money pays it, and it is never owed" do
    booked = lesson
    with_payments do |fake|
      payment = card_replaced_during(booked, fake)
      fake.intent_becomes(payment.intent_id, "SUCCEEDED")
      run_at("2026-12-15 11:05")
      assert_equal [ "completed", "charged", nil ], [ booked.reload.status, payment.reload.status, booked.unpaid_charge ]

      # Airwallex's message about it arrives after all.
      Payments::Sync.new(payment, now: t("2026-12-15 11:10")).call
      assert_equal [ [ 7612 ], [] ], [ CoachEarning.where(lesson: booked).pluck(:amount_cents), fake.held ]
    end
  end

  test "a card replaced during the lesson while its old payment had no answer: the old card says no, and the new one isn't asked" do
    booked = lesson
    with_payments do |fake|
      payment = card_replaced_during(booked, fake)
      payment.update!(status: "starting")
      fake.intent_becomes(payment.intent_id, "REQUIRES_PAYMENT_METHOD")
      asked = []
      declines = ->(id, **) { (asked << id) && Payments::Hold.new(status: "declined", failure_code: "consent_disabled") }
      fake.stub(:confirm_hold, declines) { 2.times { run_at("2026-12-15 11:05") } }
      assert_equal [ [ payment.intent_id ], "completed", "consent_disabled" ],
                   [ asked, booked.reload.status, booked.unpaid_charge&.reason ]
    end
  end

  # The hold was never placed, so the card is asked at the lesson's end, and says no a moment later. The block runs in between.
  def asked_and_refused(fake)
    refused = lambda do |*, **|
      yield
      Payments::Hold.new(status: "declined", failure_code: "issuer_declined")
    end
    fake.stub(:confirm_hold, refused) { run_at("2026-12-15 11:05") }
  end

  test "Daniel agrees that he didn't show up while the card is being asked: the lesson stays cancelled and Sarah owes nothing" do
    give_card(sarah)
    missed = lesson
    with_payments do |fake|
      asked_and_refused(fake) do
        # Sent in the lesson's last minute, and saved once the job had its list of lessons.
        NoShows::Report.new(sarah, Lesson.find(missed.id), now: t("2026-12-15 10:59")).call
        NoShows::Answer.new(Lesson.find(missed.id), agree: true, now: Time.current, by: daniel.user).call
      end
      assert_equal [ "cancelled", "coach_no_show" ], [ missed.reload.status, missed.cancellation.reason ]
      assert_nil missed.unpaid_charge
      assert_empty Notification.where(user: sarah, kind: "lesson_unpaid")
      assert_empty CoachEarning.where(lesson: missed)
    end
  end

  test "staff cover a lesson while its card is being asked: Daniel is paid once, and Sarah owes it once" do
    give_card(sarah)
    taught = lesson
    nina = users(:nina)
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    with_payments do |fake|
      asked_and_refused(fake) do
        User.where(id: sarah.id).update_all(switched_off_at: Time.current)
        SwitchedOff.cover(Lesson.find(taught.id), by: nina, now: Time.current)
      end
      assert_equal [ [ "lesson_charge", taught.fee.coach_receives_cents(8000) ] ], CoachEarning.where(lesson: taught).pluck(:source, :amount_cents)
      assert_equal [ "completed", 8000, "account_switched_off", nina ],
                   [ taught.reload.status, *UnpaidCharge.where(lesson: taught).sole.then { [ _1.amount_cents, _1.reason, _1.covered_by ] } ]
      assert_empty Notification.where(user: sarah, kind: "lesson_unpaid")
    end
  end

  test "a lesson whose student says the coach didn't show up waits for the answer before it is charged" do
    give_card(sarah)
    taught = lesson
    missed = lesson(starts_at: t("2026-12-15 14:00"))
    with_payments do |fake|
      [ taught, missed ].each { Payments::PlaceHold.new(_1, now: booked_at).call }
      NoShows::Report.new(sarah, taught, now: t("2026-12-15 10:12")).call
      NoShows::Report.new(sarah, missed, now: t("2026-12-15 14:12")).call
      run_at("2026-12-15 15:05")
      assert_equal %w[confirmed confirmed], [ taught, missed ].map { _1.reload.status }
      assert_empty fake.captured

      # Daniel says the first went ahead, so it is charged; nobody answers the second.
      NoShows::Answer.new(taught, agree: false, now: t("2026-12-15 16:00"), by: users(:daniel)).call
      run_at("2026-12-15 16:05")
      assert_equal "completed", taught.reload.status
      assert_equal 1, fake.captured.size
      travel_to(t("2026-12-16 00:00")) { LapseRequestsJob.perform_now }
      run_at("2026-12-16 00:05")
      assert_equal "cancelled", missed.reload.status
      assert_equal 1, fake.captured.size
      travel_to(t("2026-12-16 00:10")) { CardHoldsJob.perform_now }
      assert_equal "released", missed.card_payments.sole.reload.status
      assert_equal 1, CoachEarning.where(lesson: [ taught, missed ]).count
    end
  end

  test "credit the payer got since booking is used before the card, and the hold is let go when it pays for it all" do
    give_card(sarah)
    part = lesson
    whole = lesson(starts_at: t("2026-12-15 14:00"))
    with_payments do |fake|
      [ part, whole ].each { Payments::PlaceHold.new(_1, now: booked_at).call }
      batch = CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 90,
                                  added_at: t("2026-12-13 10:00"), expires_on: Date.new(2030, 1, 1))

      # 10:00 - 11:00 takes an hour of it and is charged nothing; 2:00 - 3:00 takes the last half hour.
      run_at("2026-12-15 11:00")
      run_at("2026-12-15 15:00")
      assert_equal [ "completed", "completed" ], [ part, whole ].map { _1.reload.status }
      assert_equal [ 60, 30 ], [ part, whole ].map(&:reserved_credit_minutes)
      assert_equal [ "used" ], batch.credit_uses.pluck(:status).uniq
      assert_equal [ "held", nil ], [ part.card_payments.sole.status, part.card_payments.sole.charged_cents ]
      assert_equal [ "charged", 4000 ], [ whole.card_payments.sole.status, whole.card_payments.sole.charged_cents ]
      assert_equal 1, fake.captured.size
      assert_equal 1, CoachEarning.where(lesson: [ part, whole ]).count

      travel_to(t("2026-12-15 15:05")) { CardHoldsJob.perform_now }
      assert_equal "released", part.card_payments.sole.status
      assert_equal [ part.card_payments.sole.intent_id ], fake.released
    end
  end

  # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026): credit that arrives is reserved at once
  # (Credits::TopUp), so by the end of the lesson there is nothing left for this job to work out.
  test "credit reserved for a booked lesson when it arrived is used once at the end, and only the rest is charged" do
    give_card(sarah)
    part = lesson
    whole = lesson(starts_at: t("2026-12-15 14:00"))
    with_payments do |fake|
      [ part, whole ].each { Payments::PlaceHold.new(_1, now: booked_at).call }
      batch = travel_to(t("2026-12-13 10:00")) { give_credit(sarah, 90).tap { Credits::TopUp.call(_1) } }
      assert_equal [ 60, 30 ], [ part, whole ].map { _1.reload.reserved_credit_minutes }

      run_at("2026-12-15 11:00")
      run_at("2026-12-15 15:00")
      assert_equal [ "completed", "completed" ], [ part, whole ].map { _1.reload.status }
      assert_equal({ part.id => [ 60, "used" ], whole.id => [ 30, "used" ] }, batch.credit_uses.to_h { [ _1.lesson_id, [ _1.minutes, _1.status ] ] })
      assert_equal [ [ whole.card_payments.sole.intent_id, 4000 ] ], fake.captured
      assert_equal [ "charged", 4000 ], [ whole.card_payments.sole.status, whole.card_payments.sole.charged_cents ]
      assert_equal [ 3756 ], CoachEarning.where(lesson: [ part, whole ]).pluck(:amount_cents)
    end
  end

  test "a lesson paid with credits, or by someone with no saved card, just becomes completed" do
    credits = lesson(reserved_credit_minutes: 60)
    no_card = lesson(starts_at: t("2026-12-14 10:00"))
    with_payments do |fake|
      assert_no_difference -> { CoachEarning.count } do
        run_at("2026-12-15 11:05")
      end
      assert_empty fake.captured
    end
    assert_equal %w[completed completed], [ credits, no_card ].map { _1.reload.status }
  end

  test "when Airwallex can't be reached the lesson waits for the next run" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      Payments::PlaceHold.new(booked, now: booked_at).call
      fake.down = true
      run_at("2026-12-15 11:05")
      assert_equal [ "confirmed", "held" ], [ booked.reload.status, booked.card_payments.sole.status ]

      fake.down = false
      run_at("2026-12-15 11:10")
      assert_equal [ "completed", "charged" ], [ booked.reload.status, booked.card_payments.sole.status ]
    end
  end

  test "a card declined at the end leaves the lesson completed and unpaid, with no earning yet" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      assert_no_difference -> { CoachEarning.count } do
        run_at("2026-12-15 11:05")
      end
      assert_equal [ "completed", "failed" ], [ booked.reload.status, booked.card_payments.sole.status ]
      owed = booked.unpaid_charge
      assert_equal [ sarah, 8000, "issuer_declined", nil ], [ owed.payer, owed.amount_cents, owed.reason, owed.paid_at ]
      # Q68: the coach hears it too.
      assert_equal({ sarah => "lesson_unpaid", booked.coach_profile.user => "lesson_not_paid_yet" }, Notification.where(lesson: booked).to_h { [ _1.user, _1.kind ] })

      # Later runs don't try the card again on their own.
      fake.decline_with = nil
      run_at("2026-12-15 11:10")
      assert_empty fake.captured
      assert_equal 1, booked.card_payments.count
    end
  end

  test "an unpaid lesson whose late payment was held but not yet taken is finished by the next run" do
    give_card(sarah)
    booked = lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      run_at("2026-12-15 11:05")
      fake.decline_with = nil
      # Paying got as far as the hold before Airwallex stopped answering.
      travel_to(t("2026-12-16 09:00")) { Payments::PlaceHold.new(booked, now: Time.current).call }

      run_at("2026-12-16 09:05")
      assert_equal t("2026-12-16 09:05"), booked.unpaid_charge.reload.paid_at
      assert_equal %w[failed charged], booked.card_payments.order(:created_at).map(&:status)
      assert_equal 7612, daniel.coach_earnings.find_by!(lesson: booked).amount_cents
    end
  end

  test "a late payment that can't be taken is reported to staff, and the next one is taken all the same" do
    give_card(sarah)
    ended = [ lesson, lesson(starts_at: t("2026-12-15 14:00")) ]
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      run_at("2026-12-15 15:05")
      fake.decline_with = nil
      travel_to(t("2026-12-16 09:00")) { ended.each { Payments::PlaceHold.new(_1, now: Time.current).call } }
      first = UnpaidCharge.owing.where(lesson: ended).min_by(&:id)
      settle = Payments::Unpaid.method(:settle)
      failing = ->(charge, **with) { charge == first ? raise(KeyError) : settle.call(charge, **with) }

      reports = Payments::Unpaid.stub(:settle, failing) { capture_error_reports(KeyError) { run_at("2026-12-16 09:05") } }
      assert_equal [ "Lesson #{first.lesson_id}" ], reports.map { _1.context[:late_payment_not_taken] }
      assert_equal [ first ], UnpaidCharge.owing.where(lesson: ended)
      assert_equal 1, fake.captured.size
    end
  end

  test "a charged cancellation is charged from its hold; a free one is not" do
    give_card(sarah)
    late = lesson
    free = lesson(starts_at: t("2026-12-16 10:00"))
    with_payments do |fake|
      [ late, free ].each { Payments::PlaceHold.new(_1, now: booked_at).call }
      at = t("2026-12-14 12:00")
      Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_at: at)
      Cancellation.create!(lesson: free, reason: "student", inside_window: false, cancelled_at: at)
      [ late, free ].each { _1.update!(status: "cancelled") }

      run_at("2026-12-14 12:05")
      assert_equal "charged", late.card_payments.sole.status
      assert_equal "cancellation_charge", daniel.coach_earnings.find_by!(lesson: late).source
      assert_equal "held", free.card_payments.sole.status
      assert_nil daniel.coach_earnings.find_by(lesson: free)
      assert_equal [ 8000 ], fake.captured.map(&:last)

      # The free cancellation's hold is the holds job's to release.
      travel_to(t("2026-12-14 12:05")) { CardHoldsJob.perform_now }
      assert_equal "released", free.card_payments.sole.status
      assert_equal "charged", late.card_payments.sole.status
      travel_to(t("2026-12-14 12:10")) do
        assert_empty Payments::Charge.cancellations_owed, "a free cancellation whose hold was let go isn't looked at again"
      end
    end
  end

  # Sarah cancelled late and her hold is on record, but Airwallex has dropped it without saying so.
  def late_cancellation_whose_hold_is_gone(fake)
    late = lesson
    travel_to(booked_at) { Payments::PlaceHold.new(late, now: booked_at).call }   # made before the runs below
    Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_at: t("2026-12-14 12:00"))
    late.update!(status: "cancelled")
    fake.intent_becomes(late.card_payments.sole.intent_id, "CANCELLED")
    late
  end

  test "a late cancellation whose hold is gone, and whose fresh hold Airwallex cut short, is charged by a later run" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_whose_hold_is_gone(fake)
      fake.stub(:create_payment, ->(**) { raise Payments::Unavailable, "timeout" }) { run_at("2026-12-14 12:05") }
      assert_equal %w[released starting], late.card_payments.order(:created_at).pluck(:status)
      assert_empty fake.captured

      # The holds job leaves the payment that was started: the cancellation is still to be charged.
      travel_to(t("2026-12-14 12:07")) { CardHoldsJob.perform_now }
      run_at("2026-12-14 12:10")
      assert_equal %w[released charged], late.card_payments.order(:created_at).pluck(:status)
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal "cancellation_charge", daniel.coach_earnings.find_by!(lesson: late).source
      assert_empty UnpaidCharge.where(lesson: late)

      run_at("2026-12-14 12:15")
      assert_equal 1, fake.captured.size
    end
  end

  test "a late cancellation whose hold Airwallex dropped, and said so, is still owed: unpaid when the card then says no" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_whose_hold_is_gone(fake)
      # Airwallex's message arrives before the charge: the hold is on record as let go, with nothing after it.
      Payments::Sync.new(late.card_payments.sole, now: t("2026-12-14 12:02")).call
      assert_equal %w[released], late.card_payments.pluck(:status)

      fake.decline_with = "issuer_declined"
      run_at("2026-12-14 12:05")
      assert_equal %w[released failed], late.card_payments.order(:created_at).pluck(:status)
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: late).pluck(:amount_cents)
      assert_empty fake.captured

      # Once it is recorded as unpaid the card isn't tried again by itself, though it would now say yes.
      fake.decline_with = nil
      run_at("2026-12-14 12:10")
      assert_equal %w[released failed], late.card_payments.order(:created_at).pluck(:status)
      assert_empty fake.captured
    end
  end

  test "a late cancellation whose hold Airwallex dropped, and said so, is recorded as unpaid when no card is left to try" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_whose_hold_is_gone(fake)
      # Airwallex's message arrives before the charge, and Sarah's card has been removed since.
      Payments::Sync.new(late.card_payments.sole, now: t("2026-12-14 12:02")).call
      sarah.payment_cards.update_all(status: "removed")

      run_at("2026-12-14 12:05")
      assert_equal %w[released], late.card_payments.pluck(:status)
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: late).pluck(:amount_cents)
      travel_to(t("2026-12-14 12:10")) do
        assert_empty Payments::Charge.cancellations_owed, "once it is recorded as unpaid it isn't looked at again"
      end
      assert_empty fake.captured
    end
  end

  # Sarah's hold is let go, as it is while an old hold is being replaced, and Sarah cancels before the new one is placed.
  def late_cancellation_between_holds(inside_window: true)
    lesson.tap do |late|
      Payments::PlaceHold.new(late, now: booked_at).call
      Payments::ReleaseHold.new(late.card_payments.sole, now: t("2026-12-14 11:58")).call
      Cancellation.create!(lesson: late, reason: "student", inside_window: inside_window, cancelled_at: t("2026-12-14 12:00"))
      late.update!(status: "cancelled")
    end
  end

  test "a late cancellation whose hold had been let go just before it was cancelled is charged on the saved card, once" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_between_holds
      2.times { |n| run_at("2026-12-14 12:0#{5 + n}") }
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal %w[charged released], late.card_payments.pluck(:status).sort
      assert_equal 1, CoachEarning.where(lesson: late, source: "cancellation_charge").count
      travel_to(t("2026-12-14 12:10")) { assert_empty Payments::Charge.cancellations_owed }
    end
  end

  test "and with no card left to try it is recorded as unpaid" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_between_holds
      sarah.payment_cards.update_all(status: "removed")
      2.times { |n| run_at("2026-12-14 12:0#{5 + n}") }
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: late).pluck(:amount_cents)
      assert_empty fake.captured
      travel_to(t("2026-12-14 12:10")) { assert_empty Payments::Charge.cancellations_owed }
    end
  end

  test "one cancelled more than 30 days ago is left alone" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_between_holds
      run_at("2027-01-14 09:00")
      assert_empty fake.captured
      assert_empty UnpaidCharge.where(lesson: late)
    end
  end

  # The hold is let go because credit now pays for the lesson, and Sarah then cancels late.
  test "a late cancellation that credit paid for leaves nothing to charge, so Sarah and Daniel can close their accounts" do
    give_card(sarah)
    with_payments do |fake|
      late = lesson
      Payments::PlaceHold.new(late, now: booked_at).call
      give_credit(sarah, 60)
      Credits::Settle.new(late, now: booked_at).call
      travel_to(t("2026-12-14 11:50")) { CardHoldsJob.perform_now }
      assert_equal %w[released], late.card_payments.pluck(:status)
      Cancellation.create!(lesson: late.reload, reason: "student", inside_window: true, cancelled_at: t("2026-12-14 12:00"))
      late.update!(status: "cancelled")

      2.times { |n| run_at("2026-12-14 12:0#{5 + n}") }
      assert_empty fake.captured
      assert_empty UnpaidCharge.where(lesson: late)
      now = t("2026-12-14 12:10")
      travel_to now
      assert_empty Payments::Charge.still_to_charge(payer_id: sarah.id, now: now)
      assert_not_includes Student::CloseAccount.new(sarah, now: now).outstanding.map(&:code), "my_settling"
      Lesson.where(coach_profile: daniel, status: "confirmed", ends_at: ..now).update_all(status: "completed")
      assert_not_includes Coach::CloseAccount.new(daniel, now: now).outstanding.map(&:code), "settling"
    end
  end

  test "and one that is still to be charged holds both of them up until it is" do
    give_card(sarah)
    with_payments do
      late_cancellation_between_holds
      now = t("2026-12-14 12:02")
      travel_to now
      assert_includes Student::CloseAccount.new(sarah, now: now).outstanding.map(&:code), "my_settling"
      assert_includes Coach::CloseAccount.new(daniel, now: now).outstanding.map(&:code), "settling"
      assert_equal 1, Payments::Charge.still_to_charge(payer_id: sarah.id, now: now).size
      run_at("2026-12-14 12:05")
      travel_to t("2026-12-14 12:06")
      assert_not_includes Student::CloseAccount.new(sarah, now: now).outstanding.map(&:code), "my_settling"
    end
  end

  test "another person's old hold on the same lesson makes nobody owe" do
    taught = lesson
    with_payments do
      tom = users(:marcus)
      give_card(tom)
      Payments::PlaceHold.new(taught, now: booked_at, payer: tom).call
      Payments::ReleaseHold.new(taught.card_payments.sole, now: booked_at).call
      run_at("2026-12-15 11:05")
      assert_equal "completed", taught.reload.status
      assert_empty UnpaidCharge.where(lesson: taught)
    end
  end

  test "a hold placed in the moment a cancellation was charged is let go" do
    give_card(sarah)
    with_payments do |fake|
      late = late_cancellation_between_holds
      run_at("2026-12-14 12:05")
      Payments::PlaceHold.new(late.reload, now: t("2026-12-14 12:05")).call
      assert_equal 1, fake.held.size
      travel_to(t("2026-12-14 12:06")) { CardHoldsJob.perform_now }
      assert_empty fake.held
      assert_equal [ 8000 ], fake.captured.map(&:last)
    end
  end

  test "a free cancellation whose hold had been let go is still free" do
    give_card(sarah)
    with_payments do |fake|
      early = late_cancellation_between_holds(inside_window: false)
      run_at("2026-12-14 12:05")
      assert_empty fake.captured
      assert_empty UnpaidCharge.where(lesson: early)
    end
  end

  test "a taught lesson whose hold Airwallex dropped, and said so, is recorded as unpaid when no card is left to try" do
    give_card(sarah)
    with_payments do |fake|
      taught = lesson
      hold = Payments::PlaceHold.new(taught, now: booked_at).call
      fake.intent_becomes(hold.intent_id, "CANCELLED")
      Payments::Sync.new(hold, now: t("2026-12-15 09:55")).call
      sarah.payment_cards.update_all(status: "removed")

      2.times { |n| run_at("2026-12-15 11:0#{5 + n}") }
      assert_equal "completed", taught.reload.status
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: taught).pluck(:amount_cents)
      assert_equal 1, Notification.where(user: sarah, kind: "lesson_unpaid").count
      assert_empty CoachEarning.where(lesson: taught)
    end
  end

  # The lesson is on Tue 15 Dec, 10 to 11 am, so with no card it is cancelled on Mon 14 Dec at 10 am.
  def back_at(time)
    travel_to(t(time)) { [ CardHoldsJob, CardChargesJob ].each(&:perform_now) }
  end

  def assert_owed_once(taught)
    2.times { back_at("2026-12-15 11:05") }
    assert_equal [ "completed", 8000, "no_card" ], [ taught.reload.status, taught.unpaid_charge&.amount_cents, taught.unpaid_charge&.reason ]
    assert_equal 1, Notification.where(user: sarah, kind: "lesson_unpaid").count
    assert_match(/\ASarah had no card to charge for the lesson on /, Notification.where(kind: "lesson_not_paid_yet").sole.body)
    assert_empty CoachEarning.where(lesson: taught)
  end

  test "a lesson with no card, taught because the jobs were off from a day before it, is owed, and paying it pays the coach" do
    give_card(sarah)
    sarah.payment_cards.update_all(status: "removed")
    taught = lesson
    with_payments do
      back_at("2026-12-14 09:59")
      assert_equal "confirmed", taught.reload.status
      assert_owed_once(taught)

      travel_to(t("2026-12-15 12:00")) do
        give_card(sarah)
        Payments::Unpaid.pay(sarah, now: Time.current)
      end
      assert taught.unpaid_charge.reload.paid?
      assert_equal [ 7612 ], CoachEarning.where(lesson: taught).pluck(:amount_cents)
    end
  end

  test "so is one of a payer moved from the old app who never had a card here" do
    V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id, created_at: booked_at)
    taught = lesson
    with_payments { assert_owed_once(taught) }
  end

  test "with the jobs back before the lesson starts it is cancelled free, not owed" do
    give_card(sarah)
    sarah.payment_cards.update_all(status: "removed")
    late = lesson
    with_payments do
      back_at("2026-12-15 09:59")
      back_at("2026-12-15 11:05")
    end
    assert_equal [ "cancelled", "failed_hold", false ], [ late.reload.status, late.cancellation.reason, late.cancellation.charged? ]
    assert_nil late.unpaid_charge
  end

  test "a week the coach confirmed, whose payer was never sent the link to accept it, isn't owed" do
    give_card(sarah)
    sarah.payment_cards.update_all(status: "removed")
    week = lesson(recurring_series: RecurringSeries.create!(coach_profile: daniel, learner: learners(:sarah_koh), payer: sarah, sport: sports(:tennis),
                                                            weekday: 2, start_minute: 600, duration_minutes: 60, starts_on: "2026-12-15", status: "active",
                                                            rate_cents: 8000, coach_confirmed_at: booked_at),
                  series_usual_starts_at: t("2026-12-15 10:00"))
    with_payments { back_at("2026-12-15 11:05") }
    assert_equal "completed", week.reload.status
    assert_nil week.unpaid_charge
  end

  test "a late cancellation that credit paid for in full is left alone once its hold is let go" do
    give_card(sarah)
    with_payments do |fake|
      late = lesson
      Payments::PlaceHold.new(late, now: booked_at).call
      give_credit(sarah, 60)
      travel_to t("2026-12-14 12:00") do
        Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_at: Time.current)
        late.update!(status: "cancelled")
      end

      2.times do |n|
        travel_to(t("2026-12-14 12:05") + (n * 5).minutes) { [ CardChargesJob, CardHoldsJob ].each(&:perform_now) }
      end
      assert_equal %w[released], late.card_payments.pluck(:status)
      assert_empty fake.captured
      assert_empty fake.held
      assert_empty UnpaidCharge.where(lesson: late)
    end
  end

  # Sarah cancels a lesson 6 hours before it, minutes after it was booked or moved there, so the holds check hasn't run.
  def late_cancellation_never_held
    lesson(starts_at: t("2026-12-14 18:00")).tap do |late|
      travel_to(t("2026-12-14 12:00")) { Lessons::CancelByStudent.new(sarah, late, scope: "this_lesson", now: Time.current).call }
    end
  end

  test "a late cancellation made before the lesson ever had a hold is charged on the saved card, once" do
    travel_to(booked_at) { give_card(sarah) }
    with_payments do |fake|
      late = late_cancellation_never_held
      line = -> { travel_to(t("2026-12-14 12:02")) { Student::PaymentLine.new(late.reload, sarah).then { [ _1.call, _1.short ] } } }
      assert_equal [ "Not charged yet", "Cancelled, not charged yet" ], line.call
      coach_sees = travel_to(t("2026-12-14 12:02")) { Coach::LessonDetails.new(daniel, late, now: Time.current).call[:payment] }
      assert_equal [ "S$80 on Sarah's card", "It's charged within a few minutes." ], coach_sees.values_at(:line, :note)
      3.times { |n| [ CardHoldsJob, CardChargesJob ].each { |job| travel_to(t("2026-12-14 12:05") + (n * 5).minutes) { job.perform_now } } }
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_empty fake.held
      assert_equal [ 7612 ], CoachEarning.where(lesson: late, source: "cancellation_charge").pluck(:amount_cents)
      assert_equal "S$80 charged to your card", line.call.first
    end
  end

  test "and it is recorded as unpaid when the card says no" do
    travel_to(booked_at) { give_card(sarah) }
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      late = late_cancellation_never_held
      2.times { |n| run_at("2026-12-14 12:0#{5 + n}") }
      assert_equal [ 8000 ], UnpaidCharge.where(lesson: late).pluck(:amount_cents)
      assert_equal %w[failed], late.card_payments.pluck(:status)
    end
  end

  test "a card replaced since the cancellation is charged; one first saved after it isn't" do
    travel_to(booked_at) { give_card(sarah, status: "replaced") }
    marcus = users(:marcus)
    with_payments do
      late = late_cancellation_never_held
      never_had_one = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 20:00"), ends_at: t("2026-12-14 21:00"))
      travel_to(t("2026-12-14 12:00")) { Lessons::CancelByStudent.new(marcus, never_had_one, scope: "this_lesson", now: Time.current).call }
      travel_to(t("2026-12-14 12:03")) { [ sarah, marcus ].each { give_card(_1) } }
      run_at("2026-12-14 12:05")
      assert_equal %w[charged], late.card_payments.pluck(:status)
      assert_empty never_had_one.card_payments
      assert_not UnpaidCharge.exists?(lesson: never_had_one)
    end
  end

  test "money Airwallex took before its answer was lost is recorded, and credit that came since is left alone" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      hold = Payments::PlaceHold.new(ended, now: booked_at).call
      fake.lose_answer = true
      run_at("2026-12-15 11:00")
      assert_equal %w[confirmed held], [ ended.reload.status, hold.reload.status ]

      fake.lose_answer = false
      batch = give_credit(sarah, 120)
      2.times { |n| [ CardHoldsJob, CardChargesJob ].each { |job| travel_to(t("2026-12-15 11:05") + (n * 5).minutes) { job.perform_now } } }
      assert_equal [ "completed", 0 ], [ ended.reload.status, ended.reserved_credit_minutes ]
      assert_equal [ "charged", 8000 ], [ hold.reload.status, hold.charged_cents ]
      assert_equal [ [ hold.intent_id, 8000 ] ], fake.captured
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)
      assert_equal 0, batch.reload.taken_minutes
    end
  end

  # S$160 is held for 2 hours, and the lesson is 1 hour by the time it ends.
  def made_shorter
    give_card(sarah)
    booked = lesson
    booked.update!(ends_at: booked.starts_at + 2.hours)
    hold = Payments::PlaceHold.new(booked, now: booked_at).call
    assert_equal 16_000, hold.amount_cents
    booked.update!(ends_at: booked.starts_at + 1.hour)
    [ booked, hold ]
  end

  test "Airwallex took all that was held, its message was lost, and the lesson costs less by its end: the rest is on staff's list, once" do
    with_payments do |fake|
      ended, hold = made_shorter
      fake.intent_becomes(hold.intent_id, "SUCCEEDED")
      [ "2026-12-15 11:00", "2026-12-15 11:05" ].each { run_at(_1) }

      assert_equal [ "completed", "charged", 16_000 ], [ ended.reload.status, *hold.reload.values_at(:status, :charged_cents) ]
      assert_equal [ hold.id, 8000, "all that was held was taken, and the lesson cost less" ], LeftOverPayment.sole.values_at(:card_payment_id, :amount_cents, :why)
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents), "the coach earns on S$80"
      assert_empty CardRefund.all
      assert_equal "S$160 charged to your card, HiCoach is asked to settle the other S$80", Student::PaymentLine.new(ended, sarah).call
    end
  end

  test "the same when Airwallex can't be reached at the lesson's end: the next run finds all that was taken" do
    with_payments do |fake|
      ended, hold = made_shorter
      fake.intent_becomes(hold.intent_id, "SUCCEEDED")
      fake.down = true
      run_at("2026-12-15 11:00")
      assert_equal [ "held", 0 ], [ hold.reload.status, LeftOverPayment.count ]
      fake.down = false
      run_at("2026-12-15 11:05")
      assert_equal [ "completed", 16_000, 8000 ], [ ended.reload.status, hold.reload.charged_cents, LeftOverPayment.sole.amount_cents ]
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)
    end
  end

  test "HiCoach asked for S$80 of the S$160 held and only the answer was lost: nothing is left over" do
    with_payments do |fake|
      ended, hold = made_shorter
      fake.lose_answer = true
      run_at("2026-12-15 11:00")
      fake.lose_answer = false
      run_at("2026-12-15 11:05")
      assert_equal [ "completed", 8000 ], [ ended.reload.status, hold.reload.charged_cents ]
      assert_equal [ [ hold.intent_id, 8000 ] ], fake.captured
      assert_empty LeftOverPayment.all
    end
  end

  test "a late cancellation with S$10 for the trip in what was held, all of it taken: the S$10 is left over as the distance charge" do
    give_card(sarah)
    with_payments do |fake|
      booked = lesson(surcharge_cents: 1000)
      hold = Payments::PlaceHold.new(booked, now: booked_at).call
      fake.intent_becomes(hold.intent_id, "SUCCEEDED")
      travel_to(t("2026-12-15 08:00")) { Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: Time.current).call }
      run_at("2026-12-15 11:00")
      assert_equal [ "charged", 9000 ], hold.reload.values_at(:status, :charged_cents)
      assert_equal [ 1000, LeftOverPayment::DISTANCE ], LeftOverPayment.sole.values_at(:amount_cents, :why)
      assert_equal [ 7612 ], CoachEarning.where(lesson: booked).pluck(:amount_cents)
    end
  end

  test "two charges at once, and the answer to the first is lost: the second knows what was taken, and credit that came since is left alone" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      hold = Payments::PlaceHold.new(ended, now: booked_at).call
      travel_to t("2026-12-15 11:00")
      second = Payments::Charge.new(Lesson.find(ended.id), now: Time.current)
      # The second has read the hold; the first asks for the money before the second does.
      second.define_singleton_method(:still_owed?) do
        fake.lose_answer = true
        begin
          Payments::Charge.new(Lesson.find(ended.id), now: Time.current).call
        rescue Payments::Unavailable
          fake.lose_answer = false
        end
        super()
      end
      assert_equal [ "charged", 8000 ], [ second.call.status, hold.reload.charged_cents ]
      batch = give_credit(sarah, 120)
      run_at("2026-12-15 11:05")
      assert_equal [ "completed", 0, 0 ], [ ended.reload.status, ended.reserved_credit_minutes, batch.reload.taken_minutes ]
      assert_equal [ "charged", 8000 ], [ hold.reload.status, hold.charged_cents ]
      assert_equal [ [ hold.intent_id, 8000 ] ], fake.captured
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)
    end
  end

  test "the server stopped after the money was taken and before the lesson was ended: credit that came since is left alone" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      hold = Payments::PlaceHold.new(ended, now: booked_at).call
      travel_to t("2026-12-15 11:00")
      Payments::Charge.new(Lesson.find(ended.id), now: Time.current).call
      assert_equal [ "confirmed", "charged" ], [ ended.reload.status, hold.reload.status ]
      batch = give_credit(sarah, 120)
      run_at("2026-12-15 11:05")
      assert_equal [ "completed", 0, 0 ], [ ended.reload.status, ended.reserved_credit_minutes, batch.reload.taken_minutes ]
      assert_equal [ [ hold.intent_id, 8000 ] ], fake.captured
      assert_equal [ 7612 ], CoachEarning.where(lesson: ended).pluck(:amount_cents)
    end
  end

  test "a try that never reached Airwallex leaves the lesson to credit that came since" do
    give_card(sarah)
    ended = lesson
    with_payments do |fake|
      hold = Payments::PlaceHold.new(ended, now: booked_at).call
      fake.stub(:capture, ->(*) { raise Payments::Unavailable, "timeout" }) { run_at("2026-12-15 11:00") }
      give_credit(sarah, 30)
      run_at("2026-12-15 11:05")
      assert_equal [ "completed", 30 ], [ ended.reload.status, ended.reserved_credit_minutes ]
      assert_equal [ [ hold.intent_id, 4000 ] ], fake.captured
      assert_equal 4000, hold.reload.charged_cents
    end
  end

  # The place changed once the lesson had started, or in its last minutes before: the holds check only replaces a hold
  # before the start.
  test "a lesson that came to cost more than its hold after it started is charged in full from a new hold" do
    give_card(sarah)
    dearer = lesson
    with_payments do |fake|
      Payments::PlaceHold.new(dearer, now: booked_at).call
      dearer.update!(surcharge_cents: 3000)
      travel_to(t("2026-12-15 10:10")) { CardHoldsJob.perform_now }
      2.times { |n| run_at("2026-12-15 11:0#{n * 5}") }
      assert_equal [ 11_000 ], fake.captured.map(&:last)
      assert_equal 1, fake.released.size
      assert_empty fake.held
      # S$110 less 3.6% (S$3.96) and S$1.
      assert_equal [ 10_504 ], CoachEarning.where(lesson: dearer).pluck(:amount_cents)
    end
  end

  test "and all of it is recorded as unpaid when the card says no to the new hold" do
    give_card(sarah)
    dearer = lesson
    with_payments do |fake|
      Payments::PlaceHold.new(dearer, now: booked_at).call
      dearer.update!(surcharge_cents: 3000)
      fake.decline_with = "issuer_declined"
      run_at("2026-12-15 11:00")
      assert_equal "completed", dearer.reload.status
      assert_empty fake.captured
      assert_equal [ 11_000 ], UnpaidCharge.where(lesson: dearer).pluck(:amount_cents)
    end
  end

  # A late cancellation whose hold was let go before it: the job looks at it until a card has paid.
  def late_with(starts_at:, **attributes)
    lesson(starts_at: starts_at, **attributes).tap do |late|
      Payments::PlaceHold.new(late, now: booked_at).call
      Payments::ReleaseHold.new(late.card_payments.sole, now: t("2026-12-14 11:58")).call
      Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_at: t("2026-12-14 12:00"))
      late.update!(status: "cancelled")
    end
  end

  test "a late cancellation leaves the job's list when credit pays for all of it, and only then" do
    travel_to t("2026-12-14 12:05")
    give_card(sarah)
    with_payments do
      hour = ->(clock) { t("2026-12-15 #{clock}") }
      late = { whole: late_with(starts_at: hour.("07:00")), half: late_with(starts_at: hour.("09:00")),
               distance: late_with(starts_at: hour.("11:00"), surcharge_cents: 1000, surcharge_when_no_trip: true),
               no_trip: late_with(starts_at: hour.("13:00"), surcharge_cents: 1000),
               class_asked: late_with(starts_at: hour.("15:00"), class_rates: { "1" => 9000, "2" => 6000 }) }
      late.each { |name, one| one.update_columns(reserved_credit_minutes: name == :half ? 30 : 60) }

      listed = -> { Payments::Charge.cancellations_owed.to_a }
      still_to_pay = late.values.select { Lessons::Payment.new(_1, now: booked_at).card_cents.positive? }
      assert_equal late.values_at(:half, :distance, :class_asked), still_to_pay
      assert_equal still_to_pay.to_set, listed.call.to_set

      # Its credit goes back: a card pays again, so the job takes it up.
      late[:whole].update_columns(reserved_credit_minutes: 0)
      assert_includes listed.call, late[:whole]
    end
  end

  test "late cancellations credit paid for cost the job no queries of their own" do
    give_card(sarah)
    with_payments do
      queries = -> do
        count = 0
        counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) }
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { run_at("2026-12-14 12:05") }
        count
      end
      queries.call   # what is read once for the process is read here
      none = queries.call
      3.times { |n| late_with(starts_at: t("2026-12-15 07:00") + (n * 2).hours).update_columns(reserved_credit_minutes: 60) }
      assert_equal none, queries.call
    end
  end

  test "runs every 5 minutes in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      task = config.fetch(env).fetch("card_charges")
      assert_equal "CardChargesJob", task["class"]
      runs = Fugit.parse(task["schedule"]).then { |cron| [ cron.next_time(t("2026-12-15 16:57:30")), cron.next_time(t("2026-12-15 17:01")) ] }
      assert_equal [ t("2026-12-15 17:01"), t("2026-12-15 17:06") ], runs.map { _1.to_t.in_time_zone }
    end
  end
end
