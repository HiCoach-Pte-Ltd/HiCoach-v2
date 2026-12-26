module Coach
  # The coach skips future weeks of an active series, created or not (spec, decided 6 Dec 2026; several
  # at once, Joshua, 9 Dec 2026): each is
  # a skipped week like any other (Series::SkipWeek, reason coach), so a created lesson is cancelled
  # free and a week not created yet is never created and no longer held. Skipping a lesson less than
  # 24 hours away gives the coach a penalty point, as cancelling it would.
  class SeriesWeekSkip
    DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/
    # The most weeks one call skips (the lesson offers up to 12).
    MOST_WEEKS = 52

    # An active series' week that has not started, is not skipped already, and whose lesson (if made)
    # is still open. The lesson details use it to offer only weeks that can be skipped.
    def self.skippable?(series, occurrence, lesson, now)
      series.status == "active" && occurrence.status != "skipped" &&
        (lesson&.starts_at || occurrence.starts_at) > now &&
        (lesson.nil? || Lesson::OPEN_STATUSES.include?(lesson.status))
    end

    # Why skipping this lesson gives the coach a penalty point, or nil: one point per lesson less than 24 hours
    # away, as for a coach who cancels.
    def self.penalty_reason(lesson, now) = Cancellations::Rules.decide(lesson: lesson, kind: "coach_other", now: now).penalty_reason

    # What skipping this week now does, to compare and never to show: when it is, and the penalty points it gives.
    def self.shown(starts_at, lesson, now) = [ starts_at.to_i, lesson && penalty_reason(lesson, now) ? 1 : 0 ].join("-")

    # shown: for each date, what the app said with it; when one has changed since, no week is skipped (Shown).
    # dates (or date): the weeks' usual dates, "YYYY-MM-DD", Singapore time.
    def initialize(coach_profile, series, now:, date: nil, dates: nil, shown: nil)
      @coach = coach_profile
      @series = series
      @dates = Array(dates || date).map(&:to_s).uniq
      @shown = Array(dates).map(&:to_s).zip(Array(shown)).to_h
      @now = now
    end

    # {date:, dates:, line:}, the dates earliest first (date: the first). Every week is checked before
    # any is skipped: one that can't be refuses them all. Raises ::Requests::Refused (invalid_date,
    # not_skippable, shown_changed).
    def call
      refuse("invalid_date") if @dates.empty? || @dates.size > MOST_WEEKS
      CoachLock.with(@coach) do
        @series.reload
        occurrences = Series::Occurrences.new(@series)
        weeks = @dates.map { week(occurrences, _1) }.sort_by { _1[:date] }
        refuse("not_skippable") unless weeks.all? { skippable?(_1[:occurrence], _1[:lesson]) }
        weeks.each do |w|
          said = self.class.shown((w[:lesson] || w[:occurrence]).starts_at, w[:lesson], @now)
          Shown.check!(@shown[w[:date].iso8601], said, Copy.refusal("skip_changed"))
        end

        points = weeks.count do |w|
          # Before it is cancelled: whether the coach was still asked about its payment counts (Cancellations::Rules).
          reason = w[:lesson] && self.class.penalty_reason(w[:lesson], @now)
          Series::SkipWeek.call(@series, usual_starts_at: w[:occurrence].usual_starts_at, reason: "coach", by: @coach.user, now: @now)
          PenaltyPoint.create!(coach_profile: @coach, lesson: w[:lesson], reason: reason, given_at: @now) if reason
        end

        child = OtherParents::Child.new(learner: @series.learner, payer: @series.payer, coach: @coach,
                                        times: weeks.map { _1[:lesson]&.starts_at || _1[:occurrence].starts_at })
        OtherParents.tell("cancelled", [ child ], series: @series)

        dates = weeks.map { _1[:date].iso8601 }
        { date: dates.first, dates: dates,
          line: SeriesWeekSkipLines.skipped(learner_name: @series.learner.name, payer_name: @series.payer.name,
                                            starts_at: weeks.map { _1[:lesson]&.starts_at || _1[:occurrence].starts_at },
                                            points: points) }
      end
    end

    private

    # One week asked for: its usual date, the series' occurrence and its lesson, if made.
    def week(occurrences, text)
      date = usual_date(text)
      occurrence = date && occurrences.for_usual(date.in_time_zone + @series.start_minute.minutes)
      refuse("invalid_date") unless occurrence

      { date: date, occurrence: occurrence, lesson: occurrences.lesson_for(occurrence) }
    end

    def usual_date(text)
      Date.iso8601(text) if text.match?(DATE_FORMAT)
    rescue Date::Error
      nil
    end

    def skippable?(occurrence, lesson) = self.class.skippable?(@series, occurrence, lesson, @now)

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
