module Reschedules
  # Carries out an accepted series change (spec, "Changing a series for a period", decided 6 Dec
  # 2026), from the request's lesson on: to its until_on, or for good. Called by Answer, inside the
  # coach's lock, once the request's first new time is known to be free, before the request is marked
  # accepted.
  #
  # - Refused (held_by_series), changing nothing, when another series has come to hold a covered
  #   week's new time since the change was sent; and (held_by_class) when a weekly group class has
  #   come to have one.
  # - A SeriesPeriod records the change: its offset is the new time minus this lesson's *usual*
  #   start, so the latest period wins and periods never add up (Series::Occurrences).
  # - This lesson moves to the new time; a move of its week made on its own before gives way.
  # - Every later week the change covers that still follows the pattern (Series::TakenWeeks#weeks):
  #   its lesson, if made and open, moves *to* its week's new time (never *by* the offset, so a week
  #   an earlier period already shifted isn't shifted twice); a week given another time is recorded
  #   as moved (reason coach_choice), with its lesson; a week to skip is skipped (Series::SkipWeek,
  #   reason taken: not charged, the student told). Weeks not made yet follow the period when
  #   Series::Extend makes them.
  # - A week taken since the change was sent (decided 6 Dec 2026) is skipped too and recorded on the
  #   request, like the weeks listed at sending; so is a week whose other time was taken since.
  # - Weeks skipped or moved on their own since sending, and lessons no longer open, are left alone.
  # - Every request waiting for a time a covered week now has is declined (DeclineCompeting).
  module ApplySeriesChange
    Result = Data.define(:skipped_dates, :declined_names)

    # by: whoever accepted the change, or the staff who made it. Returns Result(skipped_dates: [Date] (usual dates, earliest first), declined_names: [String]).
    def self.call(request, by:, now:)
      lesson = request.lesson
      series = lesson.recurring_series
      CoachLock.with(lesson.coach_profile) do
        usual = lesson.series_usual_starts_at.in_time_zone
        offset = offset_of(request)
        taken = Series::TakenWeeks.new(series, from_lesson: lesson, until_on: request.until_on, now: now)
        holder = taken.held_by(offset)
        raise ::Requests::Refused.new("held_by_series", Copy.held_by_series(holder)) if holder

        class_series = taken.weekly_class_at(offset)
        raise ::Requests::Refused.new("held_by_class", Copy.held_by_class(class_series)) if class_series

        choices = choices_now(request, taken, offset)
        choices.each_value(&:save!)

        SeriesWeek.where(recurring_series: series, usual_starts_at: usual, status: "moved").destroy_all
        series.series_periods.create!(from_on: usual.to_date, until_on: request.until_on, offset_minutes: offset, reschedule_request: request)
        series.reload
        lesson.move_to!(request.new_starts_at, request.new_ends_at, by: by) unless lesson.starts_at == request.new_starts_at && lesson.ends_at == request.new_ends_at

        skipped = apply_weeks(series, taken.weeks, choices, by, now)
        declined = ::Requests::DeclineCompeting.for_series(lesson.coach_profile, series.reload, except: [ series, request ], now: now,
                                                                                               usual_dates: usual.to_date..request.until_on)
        Result.new(skipped_dates: skipped, declined_names: declined)
      end
    end

    # The weeks the change would skip or move on their own if it were accepted now, on the request and not saved: so its
    # card and the press on it say the same (Student::RequestCard, Answer.shown).
    def self.look_again(request, now:)
      series = request.lesson.recurring_series
      return unless series.status == "active"

      choices_now(request, Series::TakenWeeks.new(series, from_lesson: request.lesson, until_on: request.until_on, now: now), offset_of(request))
    end

    def self.offset_of(request) = ((request.new_starts_at - request.lesson.series_usual_starts_at) / 60).round

    # The request's choices for the weeks still covered, with every week taken now skipped (put on
    # the request when it wasn't there), not saved: {usual_starts_at => RescheduleRequestWeek}.
    def self.choices_now(request, taken, offset)
      covered = taken.weeks.map(&:usual_starts_at).to_set
      choices = request.reschedule_request_weeks.select { covered.include?(_1.usual_starts_at) }.index_by(&:usual_starts_at)
      choices.each_value do |choice|
        next unless choice.choice == "move" && taken.taken_at?(choice.new_starts_at, choice.new_ends_at)

        choice.assign_attributes(choice: "skip", new_starts_at: nil, new_ends_at: nil)
      end
      taken.for_offset(offset).each do |date|
        week = taken.weeks.find { _1.usual_starts_at.to_date == date }
        choices[week.usual_starts_at] ||= request.reschedule_request_weeks.build(usual_starts_at: week.usual_starts_at, choice: "skip")
      end
      choices
    end

    # Moves, moves on their own or skips each covered week; returns the usual dates skipped.
    def self.apply_weeks(series, weeks, choices, by, now)
      occurrences = Series::Occurrences.new(series)
      lessons = occurrences.lessons_for(weeks)
      skipped = []
      weeks.each do |week|
        week_lesson = lessons[week.usual_starts_at]
        week_lesson = nil unless week_lesson && Lesson::OPEN_STATUSES.include?(week_lesson.status)
        choice = choices[week.usual_starts_at]
        case choice&.choice
        when "skip"
          Series::SkipWeek.call(series, usual_starts_at: week.usual_starts_at, reason: "taken", now: now)
          skipped << week.usual_starts_at.to_date
        when "move"
          SeriesWeek.create!(recurring_series: series, usual_starts_at: week.usual_starts_at, status: "moved", reason: "coach_choice",
                             starts_at: choice.new_starts_at, ends_at: choice.new_ends_at, lesson: week_lesson)
          move(week_lesson, choice.new_starts_at, choice.new_ends_at, by)
        else
          now_week = occurrences.for_usual(week.usual_starts_at)
          move(week_lesson, now_week.starts_at, now_week.ends_at, by)
        end
      end
      skipped
    end

    def self.move(lesson, starts_at, ends_at, by)
      return unless lesson
      return if lesson.starts_at == starts_at && lesson.ends_at == ends_at

      lesson.move_to!(starts_at, ends_at, by: by)
    end

    private_class_method :offset_of, :choices_now, :apply_weeks, :move
  end
end
