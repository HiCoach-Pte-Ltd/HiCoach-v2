module GroupClasses
  # The coach chooses whether a student who cancelled late still counts towards the class size (spec,
  # "Paying for a class", Joshua, 11 Dec 2026; LateCancel). The choice is final. The student pays the
  # same either way. Refused (Requests::Refused): not_waiting (chosen already, nothing to choose any
  # more, or the class has started), shown_changed (the others would pay something else than the choices said).
  class AnswerLateCancel
    def initialize(group_class, place_id, counts:, now:, shown: nil)
      @class = group_class
      @place_id = place_id
      @counts = counts
      @now = now
      @shown = shown
    end

    def call
      CoachLock.with(@class.coach_profile) do
        place = LateCancel.waiting(@class.reload, now: @now).find { _1.id == @place_id }
        raise Requests::Refused.new("not_waiting", why_not) unless place

        Shown.check!(@shown, LateCancel.shown(@class), Copy.refusal("late_cancel_changed"))
        place.update!(still_counts: @counts)
        LessonEvent.record!(@class, "counted", at: @now, user: @class.coach_profile.user, data: { learner: place.learner_id, counts: @counts })
        place
      end
    end

    private

    # Somebody took the place while the coach had the choice open (LateCancel.free_taken).
    def why_not
      place = @class.places.includes(:learner, :payer).find_by(id: @place_id)
      return Copy.refusal("late_cancel_answered") unless @class.to_come?(@now) && place&.status == "cancelled" && !place.late?

      Copy.late_place_taken(place.learner.name, place.payer.name)
    end
  end
end
