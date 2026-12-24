module Waivers
  # The coach gives credit back on a charged cancellation, a weather report or a lesson they taught
  # (anything Waivable). `minutes` is the new total given back, one of the waiver steps, so waiving,
  # waiving again and changing the amount up or down are the same call. Records the amount, when and
  # by whom, and tells the payer (notification cancellation_waived, weather_waived or
  # lesson_credit_given, with minutes and previous_minutes). The amount already given changes nothing
  # and records nothing, so a double tap is safe.
  #
  # Refused (Requests::Refused): not_waivable (the lesson has no charged cancellation or weather report
  # with something left to waive and isn't a paid lesson that was taught, it isn't paid yet, or it is more than 2 weeks
  # past the lesson's end, or it changes what was given while the payer's bank has the lesson's payment), invalid_amount (not one of the waiver steps; the total given back never
  # passes the lesson's length, and is never less than what lessons have already taken of it).
  class Set
    def initialize(coach_profile, lesson, minutes:, now:)
      @coach = coach_profile
      @lesson = lesson
      @minutes = minutes
      @now = now
    end

    KINDS = { "WeatherReport" => "weather_waived", "CreditRefund" => "lesson_credit_given" }.freeze

    # The Cancellation, WeatherReport or CreditRefund.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        waivable = [ @lesson.cancellation, @lesson.weather_report, CreditRefund.for(@lesson, now: @now) ].compact.find { _1.waivable?(now: @now) }
        raise Requests::Refused.new("not_waivable", Copy.refusal(why_not)) unless waivable
        raise Requests::Refused.new("invalid_amount", Copy.refusal("invalid_amount")) unless waivable.waiver_steps.include?(@minutes)
        previous = waivable.waived_minutes
        next waivable if previous == @minutes

        raise Requests::Refused.new("not_waivable", Coach::LessonDetailLines.waiver_with_the_bank(payer: payer_name, refunded: Payments::CreditGivenBack.refunded?(@lesson))) if waivable.waiver_with_the_bank?
        refuse_less_than_taken!(waivable)

        waivable.update!(waived_minutes: @minutes, waived_at: @now, waived_by: @coach.user)
        Notify.record(user: @lesson.payer, kind: KINDS.fetch(waivable.class.name, "cancellation_waived"),
                      lesson: @lesson, data: { minutes: @minutes, previous_minutes: previous })
        waivable
      end
    end

    private

    # A report that waits for the coach comes first (CreditRefund.for).
    def why_not
      if Weather.student_report_waiting?(@lesson) then "answer_weather_first"
      elsif NoShows.waiting?(@lesson) then "answer_no_show_first"
      else "not_waivable"
      end
    end

    def refuse_less_than_taken!(waivable)
      return if waivable.waiver_choices.include?(@minutes)

      raise Requests::Refused.new("invalid_amount", Coach::LessonDetailLines.waiver_taken(waivable.waiver_taken_minutes, payer: payer_name))
    end

    def payer_name = Copy.first_name(@lesson.payer.name)
  end
end
