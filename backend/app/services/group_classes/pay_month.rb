module GroupClasses
  # A student's payment for one month of a weekly class (spec, "Monthly subscriptions", built 11 Dec
  # 2026). No month is started any more (spec, "Paying": classes are paid one at a time). What is
  # left finishes the payments that were under way when monthly payments were taken out: one the
  # bank approved is taken and the student joins for that month (settle), on a page of its own
  # (Payments::MonthApproval) or from Airwallex's message about it; the rest are given up (fail!).
  #
  # shortcut: kept only for payments under way at the change, delete with the class_months tables
  # once no ClassMonth is open and no paid month has a class to come.
  class PayMonth
    NOT_SINGAPORE = Packages::Buy::NOT_SINGAPORE
    # What settle refuses a student who is joining for, besides their card.
    GONE = %w[class_full class_closed].freeze

    # Brings a month in line with what Airwallex says about its payment. Raises Payments::Unavailable.
    def self.settle(month, now:)
      return month if month.paid? || month.intent_id.blank?

      intent = Payments.gateway.intent(month.intent_id)
      CoachLock.with(month.coach_profile) do
        month.reload
        next month if month.paid? || month.intent_id != intent.id
        next after_failing(month, intent) if month.status == "failed"

        case intent.status
        when "REQUIRES_CAPTURE" then take(month, intent, now)
        # The money was taken on an earlier try whose answer never arrived.
        when "SUCCEEDED" then grant(month, now)
        when "CANCELLED" then month.joining ? fail!(month, "cancelled") : month.update!(intent_id: nil)
        end
        month
      end
    end

    # A payment that went further after it was given up: a hold is let go, and money already taken goes
    # back to the card.
    def self.after_failing(month, intent)
      release(month.intent_id) if intent.status == "REQUIRES_CAPTURE"
      if intent.status == "SUCCEEDED" && month.card_refunds.none?
        month.card_refunds.create!(amount_cents: month.amount_cents)
        CardRefundsJob.perform_later
      end
      month
    end

    # Nothing is taken and nobody waits for it any more: what came off it can come off another month.
    # let_go: false for a caller that lets the payment go itself (release), once the coach's lock is free.
    def self.fail!(month, code, let_go: true)
      month.taken_off.update_all(taken_off_id: nil)
      month.shares.destroy_all
      month.update!(status: "failed", failure_code: code)
      release(month.intent_id) if let_go
    end

    def self.take(month, intent, now)
      refusal = why_gone(month, now) if month.joining
      refusal ||= NOT_SINGAPORE unless card_taken?(month, intent)
      # Switched off since they approved it: the hold is let go, as for a place that went meanwhile.
      # The payer is as the database has them now: settle has just read the month again.
      refusal ||= Identity::Access::CODE if Identity::Access.refused?(month.payer)
      if refusal.nil?
        Payments.gateway.capture(month.intent_id, month.amount_cents)
        grant(month, now)
      elsif month.joining then fail!(month, refusal)
      else
        release(month.intent_id)
        month.update!(failure_code: refusal, intent_id: nil)
      end
    end

    # Why a student can't join any more, or nil. The shares are the classes they would pay for.
    def self.why_gone(month, now)
      series = month.group_class_series
      classes = month.shares.includes(:group_class).map(&:group_class)
      return "class_closed" unless series.status == "active" && classes.all? { _1.starts_at > now }
      return if series.members.confirmed.exists?(learner_id: month.learner_id)

      here = GroupClassPlace.confirmed.where(learner_id: month.learner_id, group_class: classes).pluck(:group_class_id)
      full = classes.any? { |c| c.status == "open" && !here.include?(c.id) && c.joined >= c.capacity }
      "class_full" if full || WaitingList.spaces_every_week(series) < 1
    end

    # A card issued in Singapore or, when Airwallex doesn't say where, the payer's saved card, which
    # was checked when it was saved.
    def self.card_taken?(month, intent)
      return Payments.card_allowed?(intent.issuer_country) if intent.issuer_country

      intent.consent_id.present? && month.payer.payment_cards.active.exists?(consent_id: intent.consent_id)
    end

    # The month is paid: someone joining gets their places, and each class knows whose it is.
    def self.grant(month, now)
      month.update!(status: "paid", paid_at: now, failure_code: nil)
      give(month.group_class_series, month.learner, month.payer, now: now) if month.joining
      month.shares.includes(:group_class).find_each do |share|
        # Away that week, so they have no place in it; it is paid for all the same.
        place = share.group_class.places.find_or_create_by!(learner_id: month.learner_id) do |made|
          made.assign_attributes(payer: month.payer, status: "cancelled", cancelled_at: now, monthly: true)
        end
        share.update!(group_class_place: place)
      end
      month
    end

    # The student is in the weekly class, with this month paid for. The coach is told when they are
    # new to it (class_joined). Run it inside the coach's lock.
    def self.give(series, learner, payer, now:)
      new_here = !series.members.confirmed.exists?(learner: learner)
      classes = Monthly.places_for(series, learner, now)
      return if classes.empty?

      TakePlaces.call([ learner ], payer: payer, classes: classes, now: now, every_week: true, monthly: true)
      return unless new_here

      first = classes.first
      Notify.record(user: series.coach_profile.user, kind: "class_joined",
                    data: { group_class_id: first.id, title: first.shown_title, starts_at: first.starts_at.in_time_zone.iso8601,
                            learner_names: [ learner.name ], payer_name: payer.name, joined: first.joined, capacity: first.capacity,
                            pays_monthly: true })
    end

    # Lets a payment go. Airwallex drops one nobody finishes, so a try that fails is left.
    def self.release(intent_id)
      Payments.gateway.release(intent_id) if intent_id.present?
      true
    rescue Payments::Unavailable => e
      Rails.logger.warn("Class month's payment #{intent_id} not let go: #{e.message}")
      true
    end

    private_class_method :after_failing, :take, :why_gone, :card_taken?, :grant

    def initialize(month, now:)
      @month = month
      @now = now
    end

    # What Airwallex's form needs for the payer to pay it on its page, with a payment of its own.
    # Raises Payments::Unavailable.
    def start
      payer = @month.payer
      self.class.release(@month.intent_id)
      setup = gateway.start_payment(customer_id: payer.airwallex_customer_id, amount_cents: @month.amount_cents,
                                    order_id: "class-month-#{@month.id}")
      @month.update!(intent_id: setup.intent_id)
      { intent_id: setup.intent_id, client_secret: setup.client_secret, currency: Payments::CURRENCY, env: gateway.env,
        customer_id: payer.airwallex_customer_id }
    end

    private

    def gateway = Payments.gateway
  end
end
