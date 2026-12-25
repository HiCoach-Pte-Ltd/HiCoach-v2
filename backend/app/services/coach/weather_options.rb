module Coach
  # The Report-weather sheet: the times play could have stopped at (every 5 minutes from the start to
  # now, those that leave credit to give back), each with the sentences saying what it means; before
  # the start, the way to cancel for weather instead. Refuses (not_reportable) a lesson that is not
  # confirmed, has ended or already has a report. Changes nothing.
  class WeatherOptions
    BEFORE_START = {
      line: "The lesson hasn't started. If weather stops it before then, cancel it for weather.",
      button: "Cancel for weather"
    }.freeze
    # More than 2 hours before the start a lesson can't be cancelled for weather yet (spec, 7 Dec 2026).
    TOO_EARLY = {
      line: "The lesson hasn't started. You can cancel it for weather from 2 hours before it starts.",
      button: nil
    }.freeze

    def initialize(coach_profile, lesson, now:)
      @coach = coach_profile
      @lesson = lesson
      @now = now
      @payment = Lessons::Payment.new(lesson, now: now)
      @payer = @payment.payer_first_name
      @step = Weather.step_minutes_for(lesson)
    end

    def call
      Weather.check_open!(@lesson, now: @now)
      { lesson: LessonCard.call(@lesson),
        step_line: Weather.step_line(@step, "lesson"),
        before_start: before_start,
        stop_times: Weather.stop_times(@lesson, now: @now, step_minutes: @step).map { stop_time(_1) } }
    end

    private

    def before_start
      return unless @now < @lesson.starts_at

      Cancellations::Rules.weather_open?(@lesson, now: @now) ? BEFORE_START : TOO_EARLY
    end

    def stop_time(stop)
      label = Copy.time(stop[:stopped_at])
      { stopped_at: LessonCard.iso(stop[:stopped_at]), label: label,
        played_minutes: stop[:played_minutes], unplayed_minutes: stop[:unplayed_minutes],
        button: "Weather stop at #{label}",
        lines: [ credit_line(stop), payment_line, LessonDetailLines::EARNINGS_UNCHANGED, lost_line(stop) ].compact.map { Copy.sentences(_1) } }
    end

    # "30 min played. Marcus gets 30 min of credit for booked or new lessons with you." A free lesson gives no
    # credit back: "30 min played. The lesson is free, so no credit comes back."
    def credit_line(stop)
      played = stop[:played_minutes].zero? ? "Nothing played." : "#{Copy.duration(stop[:played_minutes])} played."
      return "#{played} The lesson is free, so no credit comes back." if free?
      return "The whole lesson counts as played, so no credit comes back." if stop[:unplayed_minutes].zero?

      "#{played} #{@payer} gets #{Copy.credits(stop[:unplayed_minutes])} for booked or new lessons with you#{Credits::AfterPayment.once_paid(@lesson, now: @now)}."
    end

    # Why "Earnings" counts time the coach is paid for as lost (LostLessons); nil when it doesn't.
    def lost_line(stop)
      return if free? || stop[:unplayed_minutes].zero? || !worth_something?

      "Earnings counts the #{Copy.duration(stop[:unplayed_minutes])} as lost to weather, because you teach it again for no new pay."
    end

    def worth_something? = defined?(@worth_something) ? @worth_something : @worth_something = LessonWorth.new([ @lesson ]).cents(@lesson).positive?

    def free? = Cancellations::Rules.free?(@lesson)

    # What is paid for the lesson: the card in full, the lesson's credit, or both; nothing when it is free or a
    # promo code paid for all of it.
    def payment_line
      credits = @payment.credit_minutes.positive?
      card = @payment.card_cents.positive?
      if @payment.nothing_to_pay? then "#{@payer} isn't charged."
      elsif card && @payment.no_card?
        "#{"The lesson's credit is used. " if credits}#{@payer} owes #{Copy.money(@payment.card_cents)} (no card saved)."
      elsif credits && card then "The lesson's credit is used and #{@payer}'s card is charged in full."
      elsif credits then "The lesson's credit is used."
      else "#{@payer}'s card is charged in full."
      end
    end
  end
end
