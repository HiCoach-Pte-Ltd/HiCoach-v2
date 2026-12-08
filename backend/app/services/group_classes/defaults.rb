module GroupClasses
  # What a new group class starts with for a sport: the rates by class size, the size and the
  # minimum of the coach's last class in that sport, so the coach types their rates once. With no
  # class yet: the sport's hourly rate for one student, and nothing chosen for the size.
  module Defaults
    # { sport_id:, capacity: 6 or nil, min_students: 1, rates: [{students: 1, hourly_rate_cents: 8000}] }
    def self.call(coach_profile, params)
      sport = coach_profile.sport_for(params[:sport_id])
      raise Requests::Refused.new("link_sport", Copy.refusal("link_sport")) unless sport

      last = coach_profile.group_classes.where(sport: sport).order(created_at: :desc).first
      { sport_id: sport.id, capacity: last&.capacity, min_students: last&.min_students || 1,
        rates: (last ? last.rate_card : Rates.new(1 => usual_rate(coach_profile, sport))).typed }
    end

    def self.usual_rate(coach_profile, sport)
      rate = coach_profile.coach_sports.find_by!(sport: sport).hourly_rate_cents
      raise Requests::Refused.new("rate_needed", Copy.rate_needed(sport.name)) if rate.nil?

      rate
    end
    private_class_method :usual_rate
  end
end
