module GroupClasses
  # The coach makes a group class to share as one link (spec, "Group classes", answers of 8 Dec
  # 2026). Refused for a time a confirmed lesson, a series or a holiday takes, as a lesson link is
  # (LessonLinks::Check). The time isn't held: other students can still book it until the first
  # student joins the class.
  class Create
    def initialize(coach_profile, params, now:)
      @coach = coach_profile
      @params = params
      @now = now
    end

    # The class made.
    def call
      CoachLock.with(@coach) do
        form = Form.new(@coach, @params, now: @now)
        refusal = LessonLinks::Check.new(form.time).call[:refusal]
        raise Requests::Refused.new(refusal[:code], refusal[:message]) if refusal

        GroupClass.create!(coach_profile: @coach, sport: form.sport, starts_at: form.starts_at, ends_at: form.ends_at,
                           location_name: form.location_name, capacity: form.capacity, min_students: form.min_students,
                           rates: form.rates.to_h, title: form.title, description: form.description,
                           prerequisite: form.prerequisite)
      end
    end
  end
end
