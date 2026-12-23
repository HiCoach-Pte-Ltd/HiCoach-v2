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
    # the largest class is the last row; [] for none. changed: the sizes the coach changed, added or took
    # away on their screen; the others stay as they are now, as another phone may have changed them since
    # (nil: all). Raises Requests::Refused (not_found, rate_needed, usual_class_rates).
    def self.set!(coach_profile, coach_sport_id, given, changed: nil)
      CoachLock.with(coach_profile) do
        coach_sport = coach_profile.coach_sports.includes(:sport).find_by(id: coach_sport_id.to_s)
        raise Requests::Refused.new("not_found", "That isn't one of your sports.") unless coach_sport
        raise Requests::Refused.new("rate_needed", Copy.rate_needed(coach_sport.sport.name)) if coach_sport.hourly_rate_cents.nil?

        rates = given == [] ? {} : read(given)
        rates = only_changed(coach_sport.class_rates.transform_keys(&:to_i), rates, changed) if changed.is_a?(Array) && rates.any?
        coach_sport.update!(class_rates: rates)
      end
    end

    def self.read(given)
      rates = Rates.read(given, code: "usual_class_rates")
      sizes = rates.typed.map { _1[:students] }
      Rates.refuse("usual_class_rates") unless sizes == (2..rates.largest).to_a

      rates.to_h
    end
    private_class_method :read

    # now with the changed sizes from given. No size is missed: one that is gone by now has the rate the coach
    # has on their screen.
    def self.only_changed(now, given, changed)
      given = given.transform_keys(&:to_i)
      return given if now.empty?

      taken_away = changed.any? { _1.is_a?(Integer) && _1 > given.keys.max }
      largest = taken_away ? given.keys.max : [ now.keys.max, *(given.keys & changed) ].max
      (2..largest).index_with { |size| changed.include?(size) ? given[size] : now[size] || given[size] }
    end
    private_class_method :only_changed
  end
end
