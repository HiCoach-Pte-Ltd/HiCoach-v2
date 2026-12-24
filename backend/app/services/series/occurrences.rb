module Series
  # A series' weekly lessons, worked out rather than stored: the usual weekday and time from
  # starts_on; then the latest SeriesPeriod covering the usual date shifts it by its offset; then a
  # SeriesWeek (keyed by the usual start) skips that week or moves it to its own time. Works for
  # waiting and active series, any number of weeks ahead. A series with an end date (ends_on) has no
  # week whose usual date is after it.
  class Occurrences
    # usual_starts_at: the week's usual start, which it is known by. status: normal (at the usual
    # time, or shifted by a period), moved or skipped (starts_at is then the time it would have had).
    Occurrence = Data.define(:usual_starts_at, :starts_at, :ends_at, :status)

    # change: a waiting series change (a RescheduleRequest, scope until or all_later) to work the
    # weeks out as if it were accepted: its period laid over the others (the latest wins), its
    # lesson's week following the period, and its weeks to skip or move as chosen (weeks already
    # skipped or moved on their own stay so). Use for_change to see only the weeks it covers.
    def initialize(series, change: nil)
      @series = series
      @change = change
    end

    # The weeks a waiting series change would give the series, limited to the weeks it covers (from
    # its lesson's week to its until_on, or every later week).
    def self.for_change(request)
      lesson = request.lesson
      first_on = lesson.series_usual_starts_at.in_time_zone.to_date
      WeeksIn.new(new(lesson.recurring_series, change: request), first_on..request.until_on)
    end

    # The lessons made for many series' weeks ({ series => its occurrences }), by [series id, usual
    # start], in one query.
    def self.lessons_for_all(weeks)
      usual = weeks.values.flatten.map(&:usual_starts_at).uniq
      return {} if usual.empty?

      Lesson.where(recurring_series_id: weeks.keys.map(&:id), series_usual_starts_at: usual).includes(:cancellation)
            .index_by { [ _1.recurring_series_id, _1.series_usual_starts_at ] }
    end

    # The occurrences that start at or after from_time and before to_time, earliest first.
    def between(from_time, to_time)
      margin = max_shift_days + 1
      first = [ from_time.in_time_zone.to_date - margin, first_usual_date ].max
      last = [ to_time.in_time_zone.to_date + margin, @series.ends_on ].compact.min
      return [] if first > last

      offset = (first - first_usual_date) % 7
      first += (7 - offset) % 7
      (first..last).step(7)
                   .map { occurrence_on(_1) }
                   .select { _1.starts_at >= from_time && _1.starts_at < to_time }
                   .sort_by(&:starts_at)
    end

    # The occurrence that shares at least a minute with the time (Overlap), or nil. A week that still
    # happens comes before a skipped one.
    def at(starts_at, ends_at)
      between(starts_at - 1.day, ends_at)
        .select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
        .min_by { _1.status == "skipped" ? 1 : 0 }
    end

    # The last date anything changes the weekly pattern: the first week, a period's ends, a week
    # change. After it each week is the one before plus 7 days.
    def settled_on
      dates = [ first_usual_date ] + periods.flat_map { [ _1.from_on, _1.until_on ] }.compact +
              weeks.values.flat_map { [ _1.usual_starts_at, _1.starts_at ] }.compact.map { _1.in_time_zone.to_date }
      dates.max
    end

    # The occurrence known by this usual start, or nil when it is not one of the series' weeks.
    def for_usual(usual_starts_at)
      date = usual_starts_at.in_time_zone.to_date
      return if date < first_usual_date || (date - first_usual_date) % 7 != 0 || (@series.ends_on && date > @series.ends_on)

      occurrence = occurrence_on(date)
      occurrence if occurrence.usual_starts_at == usual_starts_at
    end

    # The week's start in the series' weekly pattern: its usual start shifted by the latest period
    # covering it, whatever a week change does to it (the time a "stays on" line names).
    def pattern_start(usual_starts_at)
      usual_starts_at.in_time_zone + period_offset(usual_starts_at.in_time_zone.to_date).minutes
    end

    # When a skipped week (a SeriesWeek) is on again: its cancelled lesson's own time, or, when the weekly lesson changed
    # its time since that was cancelled, the week's new one, as long as the lesson was. The week's time when no lesson was made
    # for it; nil when the weekly lesson has no such week any more. A lesson that was charged stays cancelled, at its own time.
    def time_back(week)
      lesson = week.lesson
      own = [ lesson.starts_at, lesson.ends_at ] if lesson
      return own if lesson && (lesson.cancellation.nil? || lesson.cancellation.charged? || !changed_since?(lesson, week.usual_starts_at))

      occurrence = for_usual(week.usual_starts_at)
      return own unless occurrence

      [ occurrence.starts_at, lesson ? occurrence.starts_at + (lesson.ends_at - lesson.starts_at) : occurrence.ends_at ]
    end

    # When a skipped week (a SeriesWeek) was on before it was skipped: its cancelled lesson's time or, with none made, the
    # weekly lesson's time that week as it was then.
    def time_before(week)
      return [ week.lesson.starts_at, week.lesson.ends_at ] if week.lesson

      starts_at = week.usual_starts_at.in_time_zone + offset_at(week.usual_starts_at, week.created_at).minutes
      [ starts_at, starts_at + @series.duration_minutes.minutes ]
    end

    # A start with the weekday and time the weekly lesson has once every change for a period is over: "Sundays at
    # 3:00 pm" for one moved for good from Saturdays (its own weekday and start_minute never change).
    def lasting_start
      weeks_on = [ (settled_on - first_usual_date).to_i, 0 ].max / 7 + 1
      pattern_start((first_usual_date + weeks_on * 7).in_time_zone + @series.start_minute.minutes)
    end

    # The series lesson made for this week, in any status, or nil. A lesson knows its week by
    # series_usual_starts_at, wherever it has moved since.
    def lesson_for(occurrence)
      lessons_for([ occurrence ])[occurrence.usual_starts_at]
    end

    # The lessons made for these weeks, by usual start, in one query.
    def lessons_for(occurrences)
      return {} if occurrences.empty?

      @series.lessons.where(series_usual_starts_at: occurrences.map(&:usual_starts_at)).index_by(&:series_usual_starts_at)
    end

    private

    # Kept once worked out: the pickers ask about the same weeks for every slot they show.
    def occurrence_on(date) = (@occurrences ||= {})[date] ||= work_out(date)

    def work_out(date)
      usual = date.in_time_zone + @series.start_minute.minutes
      starts_at = usual + period_offset(date).minutes
      week = weeks[usual]

      if week&.status == "moved"
        Occurrence.new(usual_starts_at: usual, starts_at: week.starts_at, ends_at: week.ends_at, status: "moved")
      else
        Occurrence.new(usual_starts_at: usual, starts_at: starts_at, ends_at: starts_at + @series.duration_minutes.minutes,
                       status: week ? "skipped" : "normal")
      end
    end

    # The latest period covering the usual date wins.
    def period_on(date, among = periods) = among.reverse.find { _1.from_on <= date && (_1.until_on.nil? || date <= _1.until_on) }
    def period_offset(date) = period_on(date)&.offset_minutes || 0

    # Whether the weekly lesson changed this week's time after the lesson was cancelled. A lesson moved on its own before
    # that keeps its time, as an accepted change leaves such a week alone.
    def changed_since?(lesson, usual_starts_at)
      date = usual_starts_at.in_time_zone.to_date
      at = lesson.cancellation.cancelled_at
      period_on(date) != period_on(date, periods_at(at)) && lesson.starts_at == usual_starts_at + offset_at(usual_starts_at, at).minutes
    end

    # The changes there were by a moment, and what they made of the week.
    def periods_at(at) = periods.select { _1.created_at && _1.created_at <= at }
    def offset_at(usual_starts_at, at) = period_on(usual_starts_at.in_time_zone.to_date, periods_at(at))&.offset_minutes || 0

    # The first usual date: starts_on, or the first of the series' weekday after it.
    def first_usual_date
      @first_usual_date ||= @series.first_usual_date
    end

    # How many days a period or a moved week can take an occurrence from its usual date.
    def max_shift_days
      @max_shift_days ||= begin
        minutes = periods.map { _1.offset_minutes.abs } +
                  weeks.values.select { _1.status == "moved" }.map { ((_1.starts_at - _1.usual_starts_at) / 60).abs }
        (minutes.max.to_i / 1440.0).ceil
      end
    end

    def periods
      @periods ||= @series.series_periods.sort_by { [ _1.created_at, _1.id ] } + [ change_period ].compact   # uses a preloaded association
    end

    def weeks
      @weeks ||= begin
        weeks = @series.series_weeks.index_by(&:usual_starts_at)
        change_weeks(weeks) if @change
        weeks
      end
    end

    def change_usual = @change.lesson.series_usual_starts_at.in_time_zone

    def change_period
      return unless @change

      SeriesPeriod.new(from_on: change_usual.to_date, until_on: @change.until_on,
                       offset_minutes: ((@change.new_starts_at - change_usual) / 60).round)
    end

    # The change's own week follows its period; its choices apply to weeks still following the pattern.
    def change_weeks(weeks)
      weeks.delete(change_usual) if weeks[change_usual]&.status == "moved"
      @change.reschedule_request_weeks.each do |choice|
        next if weeks.key?(choice.usual_starts_at)

        weeks[choice.usual_starts_at] =
          if choice.choice == "move"
            SeriesWeek.new(usual_starts_at: choice.usual_starts_at, status: "moved", starts_at: choice.new_starts_at, ends_at: choice.new_ends_at)
          else
            SeriesWeek.new(usual_starts_at: choice.usual_starts_at, status: "skipped")
          end
      end
    end
  end
end
