module GroupClasses
  # What a new group class starts with for a sport: the coach's usual rates by class size from
  # Settings (UsualRates), taking as many students as they have a rate for. A coach who hasn't set
  # them starts with the rates and size of their last class in that sport, and with no class yet,
  # the sport's hourly rate for one student and nothing chosen for the size. "Needs at least" starts
  # as the last class's.
  module Defaults
    # { sport_id:, capacity: 6 or nil, min_students: 1, rates: [{students: 1, hourly_rate_cents: 8000}] }
    def self.call(coach_profile, params)
      sport = coach_profile.sport_for(params[:sport_id])
      raise Requests::Refused.new("link_sport", Copy.refusal("link_sport")) unless sport

      coach_sport = coach_profile.coach_sports.find_by!(sport: sport)
      last = coach_profile.group_classes.where(sport: sport, started_by_id: nil).order(created_at: :desc).first
      usual = UsualRates.for(coach_sport)
      capacity = usual ? usual.largest : last&.capacity
      rates = usual || last&.rate_card || Rates.new(1 => hourly_rate(coach_sport))
      { sport_id: sport.id, capacity: capacity, min_students: [ last&.min_students || 1, capacity ].compact.min,
        rates: rates.typed }
    end

    def self.hourly_rate(coach_sport)
      coach_sport.hourly_rate_cents || raise(Requests::Refused.new("rate_needed", Copy.rate_needed(coach_sport.sport.name)))
    end
    private_class_method :hourly_rate
  end
end
