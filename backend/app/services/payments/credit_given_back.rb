module Payments
  # Credit a student was given back for a lesson, when their bank then takes the lesson's card payment back (Joshua,
  # M128): the credit not used yet is taken from them, and comes back if the dispute is won or dropped. Without it the
  # student has the money and the hour, and the coach loses both.
  #
  # It works as a disputed package's unused credit does (Packages::Chargeback): CreditBatch#paid_back_minutes holds
  # what is taken, so it can't be booked with, and CardDispute#credit_minutes says how much. No money moves here: the
  # payment is the coach's to give back in any case (Chargeback).
  #
  # The choices that cost the student least, where the decision says nothing:
  #
  # - Credit a lesson has used stays used and nothing is owed for it. Credit a booked lesson holds stays with that lesson;
  #   if it comes free again it is taken (follow, from Credits::Settle).
  # - A lesson paid partly with credit: what was given back counts first as that credit, and only the rest is taken.
  # - HiCoach refunding all of the payment for an enquiry it accepted (Chargeback#record_refund) is the same as the bank
  #   taking it, and stays so whatever the bank does next.
  # - A dispute of part of the payment takes no credit, as for a package.
  # - Credit given after the bank took the money stays: whoever gave it could know. While the bank only asks, the coach
  #   isn't told. Until the money is back, the coach can't change what they had given (Waivers::Set).
  module CreditGivenBack
    # Not credit that is money taken early (TakenEarly), or a package's: those have rules of their own.
    SOURCES = %w[weather waiver refund decision].freeze

    # Makes the credit match the payment's disputes. Safe to run again. Call it inside CoachLock. Only for the payment that
    # paid for the lesson: a dispute of another, which paid for nothing, neither takes the credit nor gives it back.
    def self.settle(payment, now:)
      return unless payment.status == "charged" && (lesson = payment.lesson)

      CreditBatch.transaction do
        batches = CreditBatch.lock.where(lesson: lesson, source: SOURCES).order(expires_on: :desc, id: :asc).to_a
        disputes = payment.card_disputes.reload.sort_by { [ _1.opened_at, _1.id ] }
        taking = disputes.find { takes_all?(_1, payment) }
        before = batches.sum(&:paid_back_minutes)
        taking ? take(batches, lesson, taking, now) : batches.each { _1.update!(paid_back_minutes: 0) if _1.paid_back_minutes.positive? }
        held = batches.sum(&:paid_back_minutes)
        disputes.each { |dispute| dispute.update!(credit_minutes: dispute == taking ? held : 0) }
        next if held == before

        Credits::TopUp.soon(lesson) if held < before
        tell(payment, lesson, held - before)
      end
    end

    # Credit given back for these lessons came free (Credits::Settle).
    def self.follow(lesson_ids, now:)
      CardPayment.where(lesson_id: lesson_ids, id: CardDispute.where.not(card_payment_id: nil).select(:card_payment_id))
                 .find_each { settle(_1, now: now) }
    end

    # Whether the payer's bank has all the card paid for the lesson.
    def self.bank_has?(lesson) = lesson.card_payments.includes(:card_disputes).any? { |payment| payment.card_disputes.any? { takes_all?(_1, payment) } }

    # Whether it was HiCoach that refunded the payment, not the bank that has it.
    def self.refunded?(lesson) = CardDispute.joins(:card_payment).where(card_payments: { lesson_id: lesson.id }).then { |all| all.any?(&:refunded_by_hicoach?) && all.none?(&:money_taken?) }

    # Never money that paid for nothing: the lesson, and the credit given back for it, were paid another way.
    def self.takes_all?(dispute, payment)
      !payment.paid_for_nothing? && [ dispute.money_taken? ? dispute.amount_cents : 0, dispute.refunded_cents ].max >= payment.charged_cents
    end

    # Up to what was given back for the card's part of the lesson, of what can still be booked with.
    def self.take(batches, lesson, dispute, now)
      # Nothing came off the coach when a refund had already taken it all.
      taken_at = dispute.coach_earnings.where(source: "chargeback").maximum(:earned_at) || dispute.opened_at
      batches = batches.select { _1.added_at <= taken_at }
      room = [ batches.sum(&:minutes) - lesson.reserved_credit_minutes, 0 ].max - batches.sum(&:paid_back_minutes)
      batches.reject { _1.expires_on < Credits.today(now) }.each do |batch|
        minutes = [ batch.left_minutes, room ].min
        next unless minutes.positive?

        batch.update!(paid_back_minutes: batch.paid_back_minutes + minutes)
        room -= minutes
      end
    end

    # The payer, in the words for a package's payment (Push::Words::Money). Not while their account is switched off.
    def self.tell(payment, lesson, minutes)
      return if Identity::Access.refused?(payment.payer)

      Notify.record(user: payment.payer, kind: minutes.positive? ? "package_payment_taken_back" : "package_payment_given_back",
                    data: { credit_title: "the lesson on #{Copy.day_time(lesson.starts_at)}", price_cents: payment.charged_cents,
                            coach_name: lesson.coach_profile.user.name, minutes: minutes.abs, owed_cents: 0,
                            refunded: (true if minutes.positive? && refunded?(lesson)) }.compact)
    end
    private_class_method :takes_all?, :take, :tell
  end
end
