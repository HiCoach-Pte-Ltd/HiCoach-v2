module GroupClasses
  # The coach chooses whether a student who cancelled late still counts towards the class size (spec,
  # "Paying for a class", Joshua, 11 Dec 2026; LateCancel). The choice is final. The student pays the
  # same either way. Refused (Requests::Refused): not_waiting (chosen already, nothing to choose any
  # more, or the class has started).
  class AnswerLateCancel
    def initialize(group_class, place_id, counts:, now:)
      @class = group_class
      @place_id = place_id
      @counts = counts
      @now = now
    end

    def call
      CoachLock.with(@class.coach_profile) do
        place = LateCancel.waiting(@class.reload, now: @now).find { _1.id == @place_id }
        raise Requests::Refused.new("not_waiting", Copy.refusal("late_cancel_answered")) unless place

        place.update!(still_counts: @counts)
        LessonEvent.record!(@class, "counted", at: @now, user: @class.coach_profile.user, data: { learner: place.learner_id, counts: @counts })
        place
      end
    end
  end
end
