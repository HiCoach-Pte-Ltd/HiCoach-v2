module GroupClasses
  # What a month of a weekly class costs a student who pays monthly, and which classes it pays for
  # (spec, "Monthly subscriptions", Joshua, 11 Dec 2026). The coach sets one price for a month; it is
  # the same with four classes in it and with five. Someone who joins partway pays for the classes
  # left: 3 of December's 5 cost 3/5 of S$180, S$108. A class that isn't happening when the month is
  # paid for isn't paid for either.
  #
  # PayMonth takes the money, and Subscriptions does the rest of it on time.
  module Monthly
    # The most classes a month can have.
    MOST_WEEKS = 5

    # The lowest price a class can be given: one class of five still covers its own fee.
    def self.min_price_cents(duration_minutes)
      MOST_WEEKS * (1..).find { _1 >= Fees.monthly_fee_cents(_1, duration_minutes) }
    end

    # The most: what five classes would cost at the most an hourly rate can be.
    def self.max_price_cents(duration_minutes) = MOST_WEEKS * CoachSport::MAX_RATE_CENTS * duration_minutes / 60

    # How many times the class's weekday comes in a month: 4 or 5. month: its first day.
    def self.weeks_in(series, month) = (month..month.end_of_month).count { _1.cwday == series.weekday }

    # What this many classes of a month cost, half a cent rounded up.
    def self.value_cents(series, month, count)
      weeks = weeks_in(series, month)
      (series.monthly_price_cents * count * 2 + weeks) / (weeks * 2)
    end

    # An amount shared out over classes: equal parts, with the cents left over in the last.
    def self.split(cents, count)
      part = cents / count
      [ part ] * (count - 1) + [ cents - part * (count - 1) ]
    end

    # The classes a student who joins now would have a place in, soonest first. Someone in the class
    # already who changes to paying monthly keeps the places they have. learner: nil for anyone new.
    def self.places_for(series, learner, now)
      member = learner && series.members.confirmed.exists?(learner: learner)
      weeks_to_come(series, now).select do |week|
        week.places.any? { _1.learner_id == learner&.id && _1.status == "confirmed" } ||
          (!member && week.places.count { _1.status == "confirmed" } < week.capacity)
      end
    end

    # The classes a payment made now would pay for: those of this month still to come. joining: with
    # this payment; otherwise they are in the class, and a week they have given up is paid for too.
    def self.classes_to_pay(series, learner, joining:, now:)
      weeks = joining ? places_for(series, learner, now) : weeks_to_come(series, now)
      weeks = weeks.select { _1.starts_at.in_time_zone.to_date <= now.in_time_zone.to_date.end_of_month }
      return weeks if joining

      weeks.select do |week|
        week.places.any? { _1.learner_id == learner.id } ||
          StudentHolidays.away_ids([ learner.id ], series.coach_profile, week.starts_at.in_time_zone.to_date).any?
      end
    end

    # Whether a student who pays monthly is charged for another month after this one.
    def self.next_month?(series, learner, now)
      return false unless series.status == "active" && series.members.monthly.exists?(learner: learner, leaves_on: nil)

      series.ends_on.nil? || series.ends_on >= now.in_time_zone.to_date.next_month.beginning_of_month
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
      Fees.monthly_coach_receives_cents(series.monthly_price_cents, weeks * series.duration_minutes) / weeks
    end

    def self.weeks_to_come(series, now)
      series.group_classes.where(status: "open").where("starts_at > ?", now).includes(:places).order(:starts_at).to_a
    end
    private_class_method :usual_coach_cents, :weeks_to_come
  end
end
