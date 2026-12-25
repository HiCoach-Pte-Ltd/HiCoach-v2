module Admin
  # Every payment HiCoach asked of one login's cards (and PayNow), newest first, for their page in the admin panel: what
  # answers "money was taken twice". Read from the records as they are; nothing is worked out or changed here.
  # Lessons, places in a class, packages, and the months of a weekly class paid before 16 Dec 2026.
  class StudentPayments
    SHOWN = 50

    # record: the CardPayment, PackagePurchase or ClassMonth. at: when what happened last happened, or when the bank took
    # the money, if that was before the lesson (M153): the day its own list shows.
    Row = Data.define(:record, :at, :cents, :what) do
      delegate :intent_id, :card_refunds, :card_disputes, to: :record

      # "Visa ending 4242", "PayNow", or nil: a package and a month don't keep which card paid.
      def card
        return record.payment_card.label if record.is_a?(CardPayment)

        "PayNow" if record.is_a?(PackagePurchase) && record.paynow?
      end

      # What of it paid for nothing, for staff to settle on the Unpaid page.
      def left_over = record.try(:left_over_payment)
    end

    def initialize(user)
      @user = user
    end

    def rows = @rows ||= [ *cards, *packages, *months ].sort_by { [ _1.at, _1.record.id ] }.reverse

    private

    def cards
      CardPayment.where(payer: @user)
                 .includes(:payment_card, :card_refunds, :card_disputes, :left_over_payment, lesson: [ :learner, { coach_profile: :user } ],
                                                                                             group_class_place: [ :learner, { group_class: { coach_profile: :user } } ])
                 .map { |payment| Row.new(record: payment, at: payment.taken_early_at || stray(payment)&.taken_at || payment.settled_at || payment.held_at || payment.created_at,
                                          cents: card_cents(payment), what: card_words(payment)) }
    end

    # Money that came in though nothing was owed, or something else had paid already (Payments::Sync): the payment's own
    # status doesn't say that it was taken, its LeftOverPayment does.
    def stray(payment) = (payment.left_over_payment unless payment.status == "charged" || payment.taken_early_at)
    def card_cents(payment) = stray(payment)&.amount_cents || payment.charged_cents || payment.amount_cents

    def card_words(payment)
      return "Taken, and it paid for nothing" if stray(payment)

      case payment.status
      when "charged" then payment.taken_before_it? ? "Taken before the #{payment.noun}" : "Taken"
      when "credited" then "Taken before the lesson, and became credit"
      when "held" then held_words(payment)
      when "needs_action" then "Waiting for the bank's approval, not taken"
      when "released" then payment.held_at ? "Held, then let go: not taken" : "Let go: not taken"
      when "failed" then "Didn't go through: not taken#{", Airwallex says: #{payment.failure_code.tr('_', ' ')}" if payment.failure_code.present?}"
      else "Not finished"
      end
    end

    # A charge says what it takes before it asks Airwallex (Payments::Charge), so an amount on a hold means that its answer
    # hasn't come.
    def held_words(payment)
      return "Taken#{" before the #{payment.noun}" if payment.taken_before_it?}" if payment.taken_early_at

      payment.charged_cents ? "Being taken: Airwallex hasn't answered yet" : "Held, not taken"
    end

    # A package that cost nothing (a promo code took all of it) has no payment.
    def packages
      PackagePurchase.packages.where(payer: @user).where.not(intent_id: nil)
                     .includes(:sport, :card_refunds, :card_disputes, coach_profile: :user)
                     .map { |bought| Row.new(record: bought, at: bought.paid_at || bought.updated_at,
                                             cents: bought.paid? ? bought.charged_cents : bought.due_cents, what: package_words(bought)) }
    end

    # A try that had failed when its money came in all the same is sent back whole (Packages::Buy.send_back).
    def package_words(bought)
      return "Taken" if bought.paid?
      return "Not finished" if bought.status == "starting"

      bought.card_refunds.any? ? "Taken for a try that had failed, so it goes back" : "Didn't go through: not taken"
    end

    def months
      ClassMonth.paid.where(payer: @user).where.not(intent_id: nil)
                .includes(:learner, :card_refunds, :card_disputes, group_class_series: { coach_profile: :user })
                .map { |month| Row.new(record: month, at: month.paid_at, cents: month.amount_cents, what: "Taken") }
    end
  end
end
