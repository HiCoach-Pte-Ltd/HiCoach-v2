module GroupClasses
  # A month of a weekly class that a student paid for in one payment (spec, "Monthly subscriptions",
  # built 11 Dec 2026). Classes are paid one at a time now (spec, "Paying"), so no month is sold or
  # taken any more: what is here is for the months already paid, which run to their end
  # (Subscriptions).
  module Monthly
    # How many times the class's weekday comes in a month: 4 or 5. month: its first day.
    def self.weeks_in(series, month) = (month..month.end_of_month).count { _1.cwday == series.weekday }

    # The classes a student who joins now would have a place in, soonest first. Someone in the class
    # already keeps the places they have.
    def self.places_for(series, learner, now)
      member = learner && series.members.confirmed.exists?(learner: learner)
      weeks_to_come(series, now).select do |week|
        week.places.any? { _1.learner_id == learner&.id && _1.status == "confirmed" } ||
          (!member && week.places.count { _1.status == "confirmed" } < week.capacity)
      end
    end

    # What the coach receives for a class from the students who pay monthly: for a month not paid for
    # yet, what one class of it would be.
    def self.coach_cents(group_class)
      return 0 unless group_class.weekly?

      shares = group_class.month_shares.joins(:class_month).where.not(status: "back").where(class_months: { status: %w[paid unpaid] })
                          .pluck("class_months.learner_id", "class_month_shares.coach_cents").to_h
      to_pay = group_class.places.confirmed.where(monthly: true).where.not(learner_id: shares.keys).count
      shares.values.sum + (to_pay.positive? ? to_pay * usual_coach_cents(group_class) : 0)
    end

    def self.usual_coach_cents(group_class)
      series = group_class.group_class_series
      return 0 unless series.monthly_price_cents

      weeks = weeks_in(series, group_class.starts_at.in_time_zone.to_date.beginning_of_month)
      group_class.fee.monthly_coach_receives_cents(series.monthly_price_cents, weeks * series.duration_minutes) / weeks
    end

    def self.weeks_to_come(series, now)
      series.group_classes.where(status: "open").where("starts_at > ?", now).includes(:places).order(:starts_at).to_a
    end
    private_class_method :usual_coach_cents, :weeks_to_come
  end
end
