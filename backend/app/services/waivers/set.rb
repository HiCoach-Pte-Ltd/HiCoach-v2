module Waivers
  # The coach gives credit back on a charged cancellation or a weather report (anything Waivable).
  # `minutes` is the new total given back, one of the waiver steps, so waiving, waiving again and
  # changing the amount up or down are the same call. Records the amount, when and by whom, and tells
  # the payer (notification cancellation_waived or weather_waived, with minutes and previous_minutes).
  # The amount already given changes nothing and records nothing, so a double tap is safe.
  #
  # Refused (Requests::Refused): not_waivable (the lesson has no charged cancellation or weather report
  # with something left to waive, or it is more than 2 weeks past the lesson's end), invalid_amount
  # (not one of the waiver steps; the total given back never passes the lesson's length).
  class Set
    def initialize(coach_profile, lesson, minutes:, now:)
      @coach = coach_profile
      @lesson = lesson
      @minutes = minutes
      @now = now
    end

    # The Cancellation or WeatherReport.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        waivable = [ @lesson.cancellation, @lesson.weather_report ].compact.find { _1.waivable?(now: @now) }
        raise Requests::Refused.new("not_waivable", Copy.refusal("not_waivable")) unless waivable
        raise Requests::Refused.new("invalid_amount", Copy.refusal("invalid_amount")) unless waivable.waiver_steps.include?(@minutes)

        previous = waivable.waived_minutes
        next waivable if previous == @minutes

        waivable.update!(waived_minutes: @minutes, waived_at: @now, waived_by: @coach.user)
        Notify.record(user: @lesson.payer, kind: waivable.is_a?(WeatherReport) ? "weather_waived" : "cancellation_waived",
                      lesson: @lesson, data: { minutes: @minutes, previous_minutes: previous })
        waivable
      end
    end
  end
end
