module GroupClasses
  # Takes a student's payment for one month of a weekly class (spec, "Monthly subscriptions", Joshua,
  # 11 Dec 2026): when they join, for the classes left, and on the 1st of each month after that
  # (Subscriptions). Classes the coach cancelled earlier come off it. Joining monthly was taken out
  # (Monthly); a joining payment started before then still finishes here.
  #
  # The amount is held on the card first and taken only once the payment can go ahead, as for a
  # package (Packages::Buy), so someone whose place went meanwhile is never charged. When their bank
  # wants to approve it they do that on a page of its own (Payments::MonthApproval), and Airwallex's
  # message about the payment runs the same check (settle) if they close it too soon.
  class PayMonth
    NOT_SINGAPORE = Packages::Buy::NOT_SINGAPORE
    # What settle refuses a student who is joining for, besides their card.
    GONE = %w[class_full class_closed].freeze

    # The ClassMonth to pay, with the classes it covers; nil when none is left this month. Run it
    # inside the coach's lock.
    def self.open(series, learner:, payer:, joining:, now:)
      month = now.in_time_zone.to_date.beginning_of_month
      # An earlier try at joining that wasn't finished.
      ClassMonth.open.where(group_class_series: series, learner: learner, month: month, joining: true).find_each { fail!(_1, "replaced") }
      classes = Monthly.classes_to_pay(series, learner, joining: joining, now: now)
      return if classes.empty?

      value = Monthly.value_cents(series, month, classes.size)
      coach = [ Fees.monthly_coach_receives_cents(value, classes.size * series.duration_minutes), 0 ].max
      back = to_take_off(series, learner, payer, value)
      record = ClassMonth.create!(group_class_series: series, learner: learner, payer: payer, month: month, joining: joining,
                                  value_cents: value, amount_cents: to_charge(value - back.sum(&:cents)))
      classes.zip(Monthly.split(value, classes.size), Monthly.split(coach, classes.size)) do |group_class, cents, coach_cents|
        record.shares.create!(group_class: group_class, cents: cents, coach_cents: coach_cents)
      end
      ClassMonthShare.where(id: back.map(&:id)).update_all(taken_off_id: record.id, updated_at: now)
      record
    end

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

    # The shares waiting to go back to this student, oldest first, as long as they fit in the price.
    # The rest waits for the month after.
    def self.to_take_off(series, learner, payer, value)
      shares = ClassMonthShare.waiting_back.where(class_months: { group_class_series_id: series.id, learner_id: learner.id, payer_id: payer.id })
                              .includes(:group_class).sort_by { _1.group_class.starts_at }
      left = value
      shares.take_while { (left -= _1.cents) >= 0 }
    end

    # Less than the least a card can be charged isn't taken at all.
    def self.to_charge(cents) = cents < Fees::MINIMUM_CHARGE_CENTS ? 0 : cents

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

    # The student is in the weekly class and pays monthly from now on. The coach is told when they are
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

    private_class_method :after_failing, :to_take_off, :to_charge, :take, :why_gone, :card_taken?, :grant

    def initialize(month, now:)
      @month = month
      @now = now
    end

    # Takes it from the payer's saved card. The month is then paid, or:
    # - joining: "starting" while the bank wants to approve it, else failed;
    # - on the 1st: "unpaid". failure_code says why ("approval", "no_card" or the bank's own).
    # Raises Payments::Unavailable; for a payer whose account is switched off too (AccountOff), whose
    # card is never held or charged.
    def call
      return CoachLock.with(@month.coach_profile) { self.class.send(:grant, @month, @now) } if @month.amount_cents.zero?

      payer = @month.payer
      Identity::Access.check_payer!(payer)
      card = payer.usable_card(@now.in_time_zone.to_date)
      return not_paid("no_card") unless card && payer.airwallex_customer_id

      # One from an earlier run that never got an answer goes first, so the card is never held twice.
      gateway.release(@month.intent_id) if @month.intent_id
      @month.update!(intent_id: gateway.create_payment(customer_id: payer.airwallex_customer_id, amount_cents: @month.amount_cents,
                                                       order_id: "class-month-#{@month.id}"))
      hold = gateway.confirm_hold(@month.intent_id, customer_id: payer.airwallex_customer_id, consent_id: card.consent_id)
      return self.class.settle(@month, now: @now) if hold.status == "held"

      not_paid(hold.status == "needs_action" ? "approval" : hold.failure_code.presence || "declined")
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

    # The try itself is let go; the student pays with a fresh one on the page.
    def not_paid(code)
      if @month.joining && code != "approval"
        self.class.fail!(@month, code)
      else
        self.class.release(@month.intent_id)
        @month.update!(status: @month.joining ? "starting" : "unpaid", failure_code: code, intent_id: nil)
      end
      @month
    end
  end
end
