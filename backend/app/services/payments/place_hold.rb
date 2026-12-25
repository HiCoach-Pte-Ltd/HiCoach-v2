module Payments
  # Holds the card for a lesson (spec, "Charging and credits", 4 and 5): the part credits don't
  # cover, on the payer's saved card, with the student absent. Nothing is taken: the charge at the
  # lesson's end comes from the hold.
  #
  # The record is saved before Airwallex is asked and again after each answer, so a request that
  # dies half way is picked up by the next call: a payment Airwallex already made is looked up, not
  # made twice. One call at a time works on a lesson's hold (the row is locked while Airwallex
  # answers).
  class PlaceHold
    # A hold is due from 6 days before the lesson until it starts, when part of it is paid by card.
    # confirming: the login about to confirm a lesson link, whose credit pays first (Lessons::Payment).
    def self.due?(lesson, now, confirming: nil)
      Payments.on? && lesson.starts_at > now && lesson.starts_at <= now + Lessons::Payment::HOLD_DAYS_BEFORE.days &&
        Lessons::Payment.new(lesson, now: now, confirming: confirming).card_cents.positive?
    end

    # When a lesson must have its hold: 24 hours before it starts, or when the student's free
    # cancellation ends if that is earlier (a 48 or 72-hour window), so a cancellation that is
    # charged always has a hold to charge. A lesson still without one then is cancelled
    # (CardHoldsJob): no lesson goes ahead without its money held (decided 8 Dec 2026).
    DEADLINE_BEFORE = 24.hours

    def self.deadline(lesson) = [ lesson.starts_at - DEADLINE_BEFORE, lesson.cancellation_window_closes_at ].min

    # When Airwallex can't be reached at the deadline, nobody is at fault: the hold is tried again until this long before the
    # lesson, and then the coach decides (AskCoach).
    LAST_TRY_BEFORE = 12.hours

    def self.last_try(lesson) = lesson.starts_at - LAST_TRY_BEFORE

    # When a payment that waits for the student's bank must be approved: the deadline, or the last try when Airwallex was
    # reached only after the deadline, so the student couldn't have been asked before it. Someone who was asked before it
    # keeps the deadline, also when they open the approval again after it, which starts a new payment. The last try too for
    # anyone whose deadline came while staff had stopped the cards (M247): asked before the stop or not, they couldn't.
    # shortcut: also for a lesson booked or moved after such a stop, to a time whose deadline was in it. Compare when it
    # was booked if that matters.
    def self.approve_by(occasion, payment)
      by = deadline(occasion)
      return last_try(occasion) if Paused.stopped_paying_at?(by, payment.subject.payer)

      late = payment.updated_at >= by && payment.subject.card_payments.exists?(created_at: ...by) && !payment.told_before?(by)
      late ? last_try(occasion) : by
    end

    # Whether the bank wants an approval of this lesson's or place's payer that they couldn't give when their time ended,
    # because staff had stopped the cards then (Paused). Asked before the stop or not: nobody says that they were late.
    def self.approval_shut?(subject, occasion)
      last = subject.card_payments.where(payer_id: subject.payer_id).order(:created_at).last
      last&.status == "needs_action" && Paused.stopped_paying_at?(approve_by(occasion, last), subject.payer)
    end

    # The saved card a hold goes on, or nil for someone who has none (or was never set up to pay by card).
    def self.card_for(payer) = (payer.payment_cards.active.first if payer&.airwallex_customer_id)

    # Booked before payments were on, by someone never set up to pay by card: nothing is held or taken for it. Not a payer
    # moved from the old app, who has no card like one whose card didn't move, and not a lesson that came to need a card (MadeLonger).
    def self.left_alone?(lesson)
      !(lesson.payer&.airwallex_customer_id || lesson.payer&.moved_from_v1? || MadeLonger.at(lesson))
    end

    # payer: whose card; the lesson's payer unless a lesson link is being confirmed by a new student.
    def initialize(lesson, now:, payer: lesson.payer)
      @lesson = lesson
      @payer = payer
      @now = now
    end

    # The CardPayment: held, needs_action or failed. Nil when the payer has never saved a card (a
    # lesson booked before payments were on). A card that has expired since is still tried, so the
    # bank's answer decides. Raises Unavailable when Airwallex can't be reached or answers something
    # unexpected; the record stays "starting" and the next call carries on from it. Raises AccountOff
    # (an Unavailable) for a payer whose account is switched off: their card is never held.
    def call
      Identity::Access.check_payer!(@payer)
      payment = on_card_now(open_payment) || start
      return payment if payment.nil? || payment.status != "starting"

      # Two steps, the payment's id at Airwallex saved before the hold is asked for: a server that stops in the
      # moment Airwallex has held the money leaves a payment the next call finds. In one step the id was lost with
      # the rest, and the card was held a second time (23 Dec 2026).
      payment.with_lock { make(payment) if payment.status == "starting" && payment.intent_id.nil? }
      payment.with_lock { (hold = ask(payment)) && finish(payment, hold) if payment.status == "starting" }
      # The card was replaced while its bank said no, or another call let this payment go for the new card meanwhile: the
      # new one is asked. This can't go round: a payment is always started on the card there is, so each round needs the
      # card to have been replaced once more.
      %w[failed released].include?(payment.status) && on_old_card?(payment) ? call : payment
    rescue AccountOff
      raise
    rescue Unavailable => e
      # Callers tell the student or coach only that it didn't work, so why is recorded here.
      Rails.logger.warn("PlaceHold: hold for #{name} #{@lesson.id} not placed: #{e.message}")
      # A class place is noted by the job that asked for it.
      KeepsFailures.not_done("Lesson #{@lesson.id}", e) if @lesson.is_a?(Lesson)
      tell_staff(e, payment) if payment && answered_no?(e)
      raise unless payment&.with_lock { counts_as_declined?(e, payment) && payment.update!(status: "failed", settled_at: @now) }

      payment
    end

    private

    # Airwallex answered, and won't take this card: a number that came over wrong from the old app, say, or a permission
    # that ended there. Not when it can't be reached, is too busy or refuses HiCoach's key (MoneyWatchJob tells of that).
    def answered_no?(error) = error.status.to_i.between?(400, 499) && [ 401, 408, 429 ].exclude?(error.status)

    # A card from the old app that Airwallex won't take is as good as declined: its payer is asked for another at once, not
    # only once the lesson is lost (Joshua, M122; CardGrace). Airwallex is asked first that nothing came of the payment:
    # the next day's try would hold the money twice.
    def counts_as_declined?(error, payment)
      payment.status == "starting" && error.is_a?(CardRefused) && @lesson.is_a?(Lesson) && @lesson.starts_at > @now &&
        CardGrace.moved_card?(payment.payment_card, @now) && gateway.intent(payment.intent_id).status == "REQUIRES_PAYMENT_METHOD"
    rescue Unavailable
      false
    end

    # It is asked again every few minutes and says the same, and nobody else would hear of it before the lesson is
    # cancelled. So each reason is told once for this card and this lesson, and kept with the payment. An open class
    # place starts a new payment at each try (GroupClasses::GivePlaces), so the ones let go count too, and so does one
    # that counted as declined.
    def tell_staff(error, payment)
      reason = error.code || "refused"
      told = @lesson.card_payments.exists?(payment_card_id: payment.payment_card_id, status: %w[starting released failed], failure_code: reason)
      payment.update_columns(failure_code: reason)
      return if told

      Rails.error.report(error, handled: true, context: { what_it_means: what_it_means(error, payment) })
    end

    # Only a refused hold is about the card. Before that (no payment made yet), or when HiCoach's key lacks a right (403),
    # another card may not help, so nobody is asked for one.
    def what_it_means(error, payment)
      about = "#{name} #{@lesson.id}, so no money is held and it may be cancelled. The payer: admin.hicoach.app/students/#{@payer.id}."
      if error.is_a?(CardRefused)
        "Airwallex refuses the saved card for #{about} Ask them to add their card again, and send this line to Claude"
      else
        "Airwallex refuses the payment itself, not the card, for #{about} It can be HiCoach's own access at Airwallex. " \
          "Ask nobody for a new card yet. Send this line to Claude"
      end
    end

    def gateway = Payments.gateway

    def open_payment = @lesson.card_payments.open.first

    # The payment follows the card its payer has now (23 Dec 2026). One still waiting on a card they have replaced is let
    # go, and nil is returned so the new card is asked; before, the old card was declined, or never approved, and the
    # lesson was cancelled although the new card is good. Airwallex is asked first: money it already holds stays held,
    # whichever card it is on, so there are never two holds. When it can't be asked, or won't let go, it raises and
    # nothing new is started.
    #
    # Not once the lesson or class has started: the payment is then left as it is, so what isn't paid at the end is owed,
    # and Pay now charges the new card (Unpaid.settle). Charging it here by itself, or waiting here for an old payment
    # Airwallex won't let go, left the coach unpaid with nothing owed (docs/decisions-to-check.md, M118).
    def on_card_now(payment)
      return payment if payment.nil? || payment.held? || !on_old_card?(payment)

      Sync.new(payment, now: @now).call
      return payment if payment.held?

      ReleaseHold.new(payment, now: @now, keep_held: true).call
      # Taken early for less than the lesson costs now, so it is credit that pays its part (TakenEarly.split): the new card
      # is asked for the rest.
      @lesson.reload if payment.status == "credited"
      payment unless %w[released failed credited].include?(payment.status)
    end

    # Whether the payer has another card now, with the lesson still to start.
    def on_old_card?(payment)
      return false if occasion.starts_at <= @now

      card = self.class.card_for(@payer) if payment.payer_id == @payer&.id
      card.present? && card.id != payment.payment_card_id
    end

    # What a class's hold does differently (ClassHold): when it is, what it is for, how much, and its name.
    def occasion = @lesson
    def what_for
      pays = Lessons::Payment.new(@lesson, now: @now, confirming: @payer)
      { lesson: @lesson, amount_cents: pays.card_cents, surcharge_cents: pays.surcharge_cents }
    end
    def name = "lesson"

    def start
      card = self.class.card_for(@payer)
      return nil unless card

      CardPayment.create!(payer: @payer, payment_card: card, status: "starting", **what_for)
    rescue ActiveRecord::RecordNotUnique
      # Another call started it a moment ago.
      open_payment
    end

    # Makes the payment at Airwallex. Nothing is held by this.
    def make(payment)
      payment.update!(intent_id: gateway.create_payment(customer_id: payment.payer.airwallex_customer_id, amount_cents: payment.amount_cents,
                                                        order_id: "#{name}-#{payment.id}"))
    end

    # Asks for the hold, unless Airwallex already has its answer: an earlier call may have asked and never heard it,
    # or stopped, or be the one that got in between the two steps above. A payment that waits for the student's
    # approval isn't asked for again: Airwallex may refuse that, and the student would never be told to approve it.
    # Nil when Airwallex took the money in place of holding it: the lesson keeps it, and nothing is asked for.
    def ask(payment)
      intent = gateway.intent(payment.intent_id)
      case intent.status
      when "REQUIRES_CAPTURE" then return Hold.new(status: "held", failure_code: nil)
      when "REQUIRES_CUSTOMER_ACTION" then return Hold.new(status: "needs_action", failure_code: nil)
      when "SUCCEEDED"
        if TakenEarly.keeps?(payment)
          TakenEarly.record(payment, intent.amount_cents, now: @now)
          return
        end
      end

      confirm(payment)
    end

    # Only a no to this very question is about the card. Not when the payment itself is in the way there (closed, say), or
    # HiCoach's key lacks a right (403).
    def confirm(payment)
      gateway.confirm_hold(payment.intent_id, customer_id: payment.payer.airwallex_customer_id, consent_id: payment.payment_card.consent_id)
    rescue Unavailable => e
      raise if !answered_no?(e) || e.status == 403 || e.code == "invalid_status_for_operation"

      raise CardRefused.new(e.message, code: e.code, status: e.status)
    end

    def finish(payment, hold)
      case hold.status
      when "held" then payment.update!(status: "held", held_at: @now, failure_code: nil)
      when "needs_action" then payment.update!(status: "needs_action", failure_code: nil)
      else payment.update!(status: "failed", failure_code: hold.failure_code, settled_at: @now)
      end
      payment
    end
  end
end
