module GroupClasses
  # The coach's usual rates by class size for one sport, kept in Settings (spec, "Group classes",
  # "Where they are set", Joshua, 8 Dec 2026). A new class starts with them (Defaults). The coach sets
  # the sizes from 2 students up; one student pays the sport's hourly rate, so a new hourly rate is
  # the one-student rate at once. Classes already made keep their own rates.
  module UsualRates
    # All the sizes with a rate, one student's included, or nil when the coach has set none.
    def self.for(coach_sport)
      return if coach_sport.class_rates.empty? || coach_sport.hourly_rate_cents.nil?

      Rates.new({ 1 => coach_sport.hourly_rate_cents }.merge(coach_sport.class_rates))
    end

    # given: [{students: 2, hourly_rate_cents: 6000}, ...] from 2 students up with no size missed, so
    # the largest class is the last row; [] for none. Raises Requests::Refused (not_found, rate_needed,
    # usual_class_rates).
    def self.set!(coach_profile, coach_sport_id, given)
      CoachLock.with(coach_profile) do
        coach_sport = coach_profile.coach_sports.includes(:sport).find_by(id: coach_sport_id.to_s)
        raise Requests::Refused.new("not_found", "That isn't one of your sports.") unless coach_sport
        raise Requests::Refused.new("rate_needed", Copy.rate_needed(coach_sport.sport.name)) if coach_sport.hourly_rate_cents.nil?

        coach_sport.update!(class_rates: given == [] ? {} : read(given))
      end
    end

    def self.read(given)
      rates = Rates.read(given, code: "usual_class_rates")
      sizes = rates.typed.map { _1[:students] }
      Rates.refuse("usual_class_rates") unless sizes == (2..rates.largest).to_a

      rates.to_h
    end
    private_class_method :read
  end
end
