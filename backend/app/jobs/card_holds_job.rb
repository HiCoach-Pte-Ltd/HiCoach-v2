# Every 5 minutes while payments are on (spec, "Charging and credits"):
#
# - A hold that no longer covers its lesson is let go, so the lesson gets a new one: the lesson was
#   moved to more than 6 days after the hold was placed (most cards drop a hold after 7), or now
#   costs more than was held.
# - Confirmed lessons starting within 6 days, with a part to pay by card and no hold yet, get their
#   hold (Payments::PlaceHold). A declined card cancels the lesson (Payments::HoldFailed).
# - No lesson goes ahead without its money held (decided 8 Dec 2026): a lesson still without a hold
#   at its deadline (Payments::PlaceHold.deadline: 24 hours before it starts, or when its free
#   cancellation ends if that is earlier) is cancelled the same way, whatever the reason: the bank
#   wants an approval the student hasn't given, or there is no card. Only when Airwallex can't be reached it waits:
#   the hold is tried until 12 hours before the lesson (PlaceHold.last_try), and then the coach decides (AskCoach).
#   Until then the hold is tried again every run, and a student whose bank wants to approve it is
#   told once for each card (lesson_needs_approval), and again when the lesson is moved or gets
#   dearer meanwhile (tell_new_terms). The one lesson left alone is one whose payer was never set up
#   to pay by card: it was booked before payments were turned on (PlaceHold.left_alone?;
#   one that credit paid for until staff made it longer isn't left alone). A payer moved from
#   the old app with no Airwallex customer isn't left alone: they have no card, like a moved payer
#   whose card didn't move, and the lesson is cancelled at its deadline (Joshua, 21 Dec 2026; spec,
#   "Cards that don't transfer"). A payer with no card is told to add one, at
#   once and then daily at 10 am, in one notice for all their lessons, and the coach sees "card missing" (Payments::CardGrace). A lesson
#   that came over as booked for the 48 hours after the move is never cancelled for its card: its payer is asked
#   to pay at once, and what isn't paid at its end is owed (CardGrace.paid_at_once). So is one that staff made longer
#   than its credit after the deadline (Payments::MadeLonger).
# - A card that came over from the old app and is declined in the 2 weeks after the move doesn't cancel
#   the lesson before its deadline: its payer is asked for another, and it is tried once a day (Joshua, M122; CardGrace.moved_card_failed?).
# - A week of a weekly lesson the coach booked as confirmed, whose payer has no saved card, isn't
#   cancelled: it is sent to them as a lesson link to accept and pay (Series::WeekAsLink).
# - A lesson whose payer's account is switched off gets no hold (Identity::Access.check_payer!) and
#   is left alone here, with none of what follows a failed hold: it was cancelled when the account
#   was switched off, and one that wasn't is cancelled the same way within a minute
#   (SwitchedOff.sweep, in LapseRequestsJob).
# - A lesson that had its hold and lost it after that deadline isn't cancelled (Joshua, 11 Dec 2026):
#   a new hold is tried, and if it can't be placed the coach chooses whether to teach it
#   (Payments::AskCoach, LostHold). A card that was declined isn't tried again every run, only a new one.
# - Holds left on lessons that are cancelled or declined and not charged for it are released
#   (Payments::ReleaseHold), and so is a hold left by a lesson link's confirmation that didn't go
#   through, or a payment still waiting on a lesson that has ended. A booking waiting for the coach
#   keeps the hold placed when it was asked for (Requests::Book), until it is answered, lapses or
#   is taken back.
# - A hold on a booked lesson that credit now pays for in full is released: the payer got the credit
#   after the hold was placed (Credits::TopUp). When the credit pays for part of the lesson the hold
#   stays as it is, and only the card's part is taken from it at the end (Payments::Charge).
#
# - Before any of it, Airwallex is asked about each payment that waits for the student's bank (Payments::AskApprovals), so
#   none that was approved is cancelled or let go because the message about it was lost.
#
# Places in group classes have their own job (ClassPaymentsJob). Only a missing card is asked for here, so that one
# notice names the lessons and the places.
#
# When Airwallex can't be reached, a release is left for the next run. A lesson or a hold that fails for another
# reason is reported and left for the next run, and the rest go on. A run that finishes is
# recorded (JobRun), so the admin panel can warn staff when the check has stopped.
class CardHoldsJob < ApplicationJob
  include PausesCards
  include KeepsFailures

  queue_as :default
  limits_concurrency(**ONE_RUN, key: "card holds")

  RUN_NAME = "card_holds".freeze

  # A lesson link's hold is placed just before it confirms; one still unconfirmed after this long
  # was left behind.
  LEFT_BEHIND_AFTER = 15.minutes

  def perform
    return unless Payments.on?

    now = Time.current
    @asked = Payments::AskApprovals.new(CardPayment.for_lessons, now: now)
    renew(now)
    place(now)
    forget_settled(now)
    let_go(now)
    JobRun.finished!(RUN_NAME, at: Time.current)
  end

  private

  def renew(now)
    held = CardPayment.where(status: "held").joins(:lesson).where(lessons: { status: "confirmed" })
                      .where("lessons.starts_at > ?", now)
    held.includes(:lesson).find_each do |payment|
      next unless outdated?(payment, now)

      take_up("hold #{payment.id}")
      Payments::ReleaseHold.new(payment, now: now).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardHoldsJob: outdated hold #{payment.id} not released: #{e.message}")
      not_done("hold #{payment.id}", e)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { outdated_hold_not_released: "Payment #{payment.id}" })
    end
  end

  # shortcut: a hold for more than the card's part (credit came after it) is kept, not swapped for a
  # smaller one, because a fresh hold can be declined and the lesson had a good one. The rest goes
  # back to the card when the lesson is charged. Swap it if banks or students mind the larger hold.
  def outdated?(payment, now)
    lesson = payment.lesson
    # Paid for: nothing to renew, unless the lesson came to cost more (Payments::TakenEarly).
    return Payments::TakenEarly.short?(payment, lesson, now: now) if payment.taken_early_at

    payment.held_at < lesson.starts_at - Lessons::Payment::HOLD_DAYS_BEFORE.days ||
      payment.amount_cents < Lessons::Payment.new(lesson, now: now).card_cents
  end

  def place(now)
    due = Lesson.where(status: "confirmed").where.not(payer_id: nil)
                .where(starts_at: now..(now + Lessons::Payment::HOLD_DAYS_BEFORE.days))
                .where.not(id: CardPayment.where(status: "held").for_lessons.select(:lesson_id))
    needs_card = {}
    due.includes(:payer, :recurring_series).find_each do |lesson|
      next unless Payments::PlaceHold.due?(lesson, now)
      # Got past the switching off: SwitchedOff.sweep cancels it as every lesson of that account was,
      # not as a failed hold.
      next if Identity::Access.refused_now?(lesson.payer)
      next Series::WeekAsLink.new(lesson, now: now).call if Series::WeekAsLink.for?(lesson) && !Payments::MadeLonger.late?(lesson)
      next if Payments::PlaceHold.left_alone?(lesson)

      take_up("Lesson #{lesson.id}")
      lost = LostHold.payment_for(lesson)
      next if lost.nil? && @asked.wait_for_hold?(lesson)

      at_once = Payments::CardGrace.paid_at_once?(lesson)
      declined_before = !lost && !at_once && Payments::CardGrace.moved_card_failed?(lesson)
      payment = try_hold(lesson, now, lost, at_once: at_once, again_after: (1.day if declined_before))
      next if payment&.held?

      if lost
        record = Payments::AskCoach.new(lesson, lost).call
        ask_to_approve(lesson, payment, coach_decides: record) if payment&.status == "needs_action" && nothing_to_do?(lesson)
      elsif at_once
        if payment&.status == "needs_action" then ask_to_approve(lesson, payment, at_once: true)
        else needs_card[lesson] = Payments::CardGrace.pay_now(lesson, now)
        end
      elsif @out_of_reach && !Payments::CardGrace.declined_payment(lesson)
        # Not when the card they have was declined before: then it is the card.
        Payments::AskCoach.new(lesson, lesson.card_payments.open.last).call if now >= Payments::PlaceHold.last_try(lesson)
      elsif never_asked?(lesson, payment, now)
        Payments::AskCoach.new(lesson, payment).call
      elsif now >= decided_at(lesson, payment) || (payment&.status == "failed" && !Payments::CardGrace.moved_card_failed?(lesson))
        Payments::HoldFailed.new(lesson, now: now, out_of_reach: @asked.out_of_reach?(lesson), unsure: @asked.unsure?(lesson)).call
      elsif payment&.status == "needs_action"
        ask_to_approve(lesson, payment)
        tell_new_terms(lesson, payment, now)
      elsif payment.nil? || payment.status == "failed"
        needs_card[lesson] = Payments::CardGrace.add_by(lesson, now)
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { lesson_not_held: "Lesson #{lesson.id}" })
    end
    all = needs_card.compact.merge(Payments::CardGrace.places(now))
    all.group_by { |booking, _| booking.payer }.each { |payer, asks| Payments::CardGrace.remind(payer, asks.to_h, now) }
  end

  # When a lesson with nothing held is cancelled.
  def decided_at(lesson, payment)
    payment&.status == "needs_action" ? Payments::PlaceHold.approve_by(lesson, payment) : Payments::PlaceHold.deadline(lesson)
  end

  # Airwallex was reached only after the last try, and the bank wants an approval nobody was asked for: the coach decides,
  # as when it still can't be reached. The student is told to fix it (lesson_hold_lost).
  def never_asked?(lesson, payment, now)
    last = Payments::PlaceHold.last_try(lesson)
    payment&.status == "needs_action" && now >= last && decided_at(lesson, payment) == last && !payment.told_before?(last)
  end

  # Whether the student read that the coach decides because Airwallex couldn't be reached, with nothing for them to do.
  def nothing_to_do?(lesson)
    Notification.where(user: lesson.payer, lesson: lesson, kind: "lesson_hold_lost").order(:created_at).last&.data&.dig("out_of_reach")
  end

  # The bank wants to approve the hold with the student, who isn't there: they are told once for each
  # payment that needs them (CardPayment#first_asked_id), with the time to approve it by (lesson_needs_approval;
  # Payments::Approval is where they do it). A lesson that goes ahead whatever happens (at_once) has no such
  # time, nor one whose coach decides about it (coach_decides, a LostHold). The lesson is locked while it is looked up,
  # so that two runs at once (one still waiting for Airwallex when the next starts) tell them once.
  def ask_to_approve(lesson, payment, at_once: false, coach_decides: nil)
    lesson.with_lock("FOR NO KEY UPDATE") do
      next if Notification.where(user: lesson.payer, lesson: lesson, kind: "lesson_needs_approval")
                          .exists?([ "data->>'payment_id' = ?", payment.first_asked_id ])

      Notify.record(user: lesson.payer, kind: "lesson_needs_approval", lesson: lesson,
                    data: { payment_id: payment.first_asked_id,
                            starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            amount_cents: payment.amount_cents, coach_name: lesson.coach_profile.user.name,
                            approve_by: (Payments::PlaceHold.approve_by(lesson, payment).in_time_zone.iso8601 unless at_once || coach_decides),
                            coach_decides: coach_decides&.status }.compact)
    end
  end

  # The lesson was moved, or came to cost more, since they were told of the payment that still waits: they are told again,
  # once for each change, by when to approve it now and how much. Cheaper needs no notice: the page asks for the new
  # amount. A class can't be moved, and its price is fixed, so only lessons need this.
  def tell_new_terms(lesson, payment, now)
    lesson.with_lock("FOR NO KEY UPDATE") do
      told = Notification.where(user: lesson.payer, lesson: lesson, kind: "lesson_needs_approval").order(:created_at).last.data
      by = Payments::PlaceHold.approve_by(lesson, payment).in_time_zone.iso8601
      cents = Lessons::Payment.new(lesson, now: now).card_cents
      next if told["approve_by"] == by && told["amount_cents"] >= cents

      Notify.record(user: lesson.payer, kind: "lesson_needs_approval", lesson: lesson,
                    data: told.merge("starts_at" => lesson.starts_at.in_time_zone.iso8601, "ends_at" => lesson.ends_at.in_time_zone.iso8601,
                                     "amount_cents" => cents, "approve_by" => by))
    end
  end

  # The CardPayment, or nil when there is no card to hold or Airwallex can't be reached (PlaceHold
  # records why). @out_of_reach: whether this try failed because it can't. again_after: how long a declined card rests
  # before it is tried again.
  def try_hold(lesson, now, lost, at_once:, again_after: nil)
    @out_of_reach = false
    since = lost ? (lost.settled_at if lost.held_at) : again_after&.before(now)
    return if (lost || at_once || again_after) && !worth_trying?(lesson, now, since: since)

    Payments::PlaceHold.new(lesson, now: now).call
  rescue Payments::Unavailable => e
    @out_of_reach = e.is_a?(Payments::OutOfReach)
    nil
  end

  # After a hold is lost (since), or for a lesson that isn't cancelled for its card, each card is tried until it is
  # declined; one from the old app once a day (since). A payment still waiting on a card
  # the payer has replaced is let go first, so the new card is the one tried.
  def worth_trying?(lesson, now, since:)
    card = lesson.payer.payment_cards.active.first
    lesson.card_payments.open.where.not(payment_card_id: card&.id).find_each { Payments::ReleaseHold.new(_1, now: now).call }
    lesson.card_payments.where(status: "failed", payment_card: card, created_at: since..).none?
  rescue Payments::Unavailable => e
    not_done("Lesson #{lesson.id}", e)
    raise
  end

  # A question the coach needn't answer any more: the money is held again, the lesson was moved or
  # cancelled, or credit pays for it. Losing a hold again then asks afresh. One whose lesson has
  # started stays, so a lesson with no card left to charge is recorded as unpaid (CardChargesJob).
  # An answered one goes only when its lesson was moved, so the old answer isn't shown on the new time.
  def forget_settled(now)
    LostHold.where(status: "teaching").joins(:lesson).merge(Lesson.where(status: "confirmed", starts_at: now..)).find_each do |record|
      record.destroy! unless LostHold.payment_for(record.lesson)
    end
    LostHold.waiting.includes(:lesson).find_each do |record|
      lesson = record.lesson
      next if lesson.status == "confirmed" && lesson.starts_at <= now

      record.destroy! unless record.unresolved?(now) && Payments::PlaceHold.due?(lesson, now) && LostHold.payment_for(lesson)
    end
  end

  # Also while staff have stopped the cards (PausesCards), and then nothing was asked before it.
  def let_go(now)
    @asked ||= Payments::AskApprovals.new(CardPayment.for_lessons, now: now)
    CardPayment.open.for_lessons.includes(:left_over_payment, lesson: :cancellation).find_each do |payment|
      next unless left_over?(payment, now)
      # Money Airwallex has taken can't be let go, and staff have it on their list, as in ClassPaymentsJob#release.
      next if payment.paid_for_nothing? && payment.left_over_payment
      next if @asked.wait?(payment.subject, since: payment.updated_at + LEFT_BEHIND_AFTER)

      take_up("hold #{payment.id}")
      Payments::ReleaseHold.new(payment, now: now).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardHoldsJob: hold #{payment.id} not released: #{e.message}")
      not_done("hold #{payment.id}", e)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { hold_not_released: "Payment #{payment.id}" })
    end
  end

  # A charged cancellation keeps its hold: the charge is taken from it. One that credit pays for in
  # full has nothing to take, so its hold is let go.
  def left_over?(payment, now)
    lesson = payment.lesson
    # Placed in the moment another one was charged: there is nothing left for it to pay.
    return true if %w[cancelled completed].include?(lesson.status) && lesson.card_payments.exists?(status: "charged")

    # Taken before the lesson: it stays with a booked one, and with a charged cancellation until CardChargesJob.
    return Credits::Settle.gone_back?(lesson) || Payments::TakenEarly.anothers?(payment, lesson) if payment.taken_early_at

    case lesson.status
    # Booked, and credit the payer got since pays for all of it: nothing is left for the card.
    when *Credits::Settle::BOOKED then Lessons::Payment.new(lesson, now: now).card_cents.zero?
    when "cancelled" then !lesson.cancellation&.charged? || Lessons::Payment.new(lesson, now: now).card_cents.zero?
    # A lesson that ended with its payment still waiting (CardChargesJob charges what is held).
    when "declined" then true
    # Not at once: the student may be approving a late payment with their bank (Payments::Approval).
    # A hold on a lesson that credit paid for in the end has nothing to charge and is let go.
    when "completed"
      payment.held? ? Lessons::Payment.new(lesson, now: now).card_cents.zero? : payment.updated_at < now - LEFT_BEHIND_AFTER
    when "waiting_for_student" then payment.updated_at < now - LEFT_BEHIND_AFTER
    else false
    end
  end
end
