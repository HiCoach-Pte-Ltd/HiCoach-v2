module Coach
  # The coach skips one future week of an active series, created or not (spec, decided 6 Dec 2026):
  # a skipped week like any other (Series::SkipWeek, reason coach), so a created lesson is cancelled
  # free and a week not created yet is never created and no longer held. Skipping a lesson less than
  # 24 hours away gives the coach a penalty point, as cancelling it would.
  class SeriesWeekSkip
    DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

    # An active series' week that has not started, is not skipped already, and whose lesson (if made)
    # is still open. The lesson details use it to offer only weeks that can be skipped.
    def self.skippable?(series, occurrence, lesson, now)
      series.status == "active" && occurrence.status != "skipped" &&
        (lesson&.starts_at || occurrence.starts_at) > now &&
        (lesson.nil? || Lesson::OPEN_STATUSES.include?(lesson.status))
    end

    # date: the week's usual date, "YYYY-MM-DD", Singapore time.
    def initialize(coach_profile, series, date:, now:)
      @coach = coach_profile
      @series = series
      @date = date.to_s
      @now = now
    end

    # {date:, line:}; raises ::Requests::Refused (invalid_date, not_skippable).
    def call
      CoachLock.with(@coach) do
        @series.reload
        occurrences = Series::Occurrences.new(@series)
        occurrence = usual_date && occurrences.for_usual(usual_date.in_time_zone + @series.start_minute.minutes)
        refuse("invalid_date") unless occurrence

        lesson = occurrences.lesson_for(occurrence)
        refuse("not_skippable") unless skippable?(occurrence, lesson)

        Series::SkipWeek.call(@series, usual_starts_at: occurrence.usual_starts_at, reason: "coach", now: @now)
        give_point(lesson) if lesson

        { date: usual_date.iso8601,
          line: SeriesWeekSkipLines.skipped(learner_name: @series.learner.name, payer_name: @series.payer.name,
                                            starts_at: lesson&.starts_at || occurrence.starts_at) }
      end
    end

    private

    def usual_date
      return @usual_date if defined?(@usual_date)

      @usual_date = (Date.iso8601(@date) if @date.match?(DATE_FORMAT))
    rescue Date::Error
      @usual_date = nil
    end

    def skippable?(occurrence, lesson) = self.class.skippable?(@series, occurrence, lesson, @now)

    # The usual 24-hour rule for a coach cancelling: one point per lesson.
    def give_point(lesson)
      reason = Cancellations::Rules.decide(lesson: lesson, kind: "coach_other", now: @now).penalty_reason
      PenaltyPoint.create!(coach_profile: @coach, lesson: lesson, reason: reason, given_at: @now) if reason
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
