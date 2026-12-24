module Admin
  # The money for one student's place in a group class, in the lesson page's words (LessonMoney). What differs: a
  # month already paid can cover the class, a place given up late is paid for all the same, and there is no credit.
  class ClassPlaceMoney < LessonMoney
    # What the lines read, to load with a class's places.
    RECORDS = [ :unpaid_charge, :disagreement, :coach_earnings, { card_payments: [ :card_refunds, :card_disputes, :left_over_payment ], month_share: :class_month } ].freeze

    def initialize(place)
      super
      @place = place
    end

    def lines
      [ *month, *owed, *waiting, *held, *charged, *late, *at_airwallex, *refunds, *left_over, *disputes, *earnings ]
    end

    private

    def month
      return unless @place.monthly

      share = @place.month_share
      return Line.new("Paid monthly", "a month paid before covers it") unless share

      back = @place.disagreement&.refunded_cents.to_i
      went = if share.status != "back" then ("#{Copy.money(back)} #{@place.disagreement.failed_refund ? "didn't go back to the card (see Disagreements)" : 'given back to the card'}" if back.positive?)
      elsif share.taken_off_id then "came off a later month"
      elsif share.refunded_at && share.class_month.card_refunds.any?(&:failed?) then "didn't go back to the card (see Disagreements)"
      elsif share.refunded_at then "#{share.class_month.refund_verb} back to the card"
      else "comes off a later month"
      end
      Line.new("Paid monthly", [ "#{Copy.money(share.cents)} of #{share.class_month.name}'s payment", went ].compact.join(", "))
    end

    # Only until the class is settled: from then the card's charge, or what is owed, says it. In a cancelled class only
    # the student who started it pays, as soon as ClassPaymentsJob runs.
    def late
      return unless @place.late? && @place.to_pay? && @place.group_class.settled_at.nil? && !charged && !@place.unpaid_charge

      cents = GroupClasses::Price.place_cents(@place)
      taken = @place.group_class.status == "cancelled" ? "not taken yet" : "taken when the class ends"
      Line.new("Late cancellation charge", "#{Copy.money(cents)}, #{taken}") if cents.positive?
    end

    def earned = @place.coach_earnings.to_a
  end
end
