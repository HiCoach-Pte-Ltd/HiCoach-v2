module Reschedules
  # The coach proposes a new time for one of their lessons (spec, "Rescheduling"): a waiting
  # reschedule request the student answers (Answer), and the student is told. The lesson keeps its
  # time until then; if nobody answers in time the request lapses and the lesson goes ahead as booked.
  #
  # scope: this_lesson; or, for a lesson of a series (spec, "Changing a series for a period",
  # decided 6 Dec 2026), until (to until_on, one of the series' next 26 usual dates) or all_later.
  # Only a time the picker offers as free can be sent (RescheduleOptions, SeriesChangeOptions). For a
  # series change, the later weeks taken at the new time (Series::TakenWeeks) don't stop it: each is
  # skipped unless weeks gives it another time, and a week may be given another time even if it isn't
  # taken. weeks: [{date (the week's usual date), choice: "skip" | "move", starts_at (for move)}];
  # a move must be a suggestion or a free time in the Monday-to-Sunday week of the week's new time
  # (Coach::TakenWeekOptions). Each week's choice is stored as a RescheduleRequestWeek.
  #
  # Several times (decided 7 Dec 2026): for one lesson (scope this_lesson), the coach may offer more
  # than one new time (times:); the student picks one. Each must be one the picker offers as free.
  # No more than the coach's reschedule setting allows, and always at least one (too_many_times;
  # spec, "Coach set-up, 7 Dec 2026"). A series change offers one time (one_time_for_series).
  #
  # Refused: invalid_scope, not_reschedulable (not confirmed, or started), reschedule_waiting (a
  # request from either side already waits on the lesson, so a second call changes nothing; for a
  # series change, also a series change waiting on another lesson of the series; for one lesson, a
  # series change waiting whose weeks include it; both named), invalid_date (the
  # until date, or a week that isn't one the change covers, or a choice that is neither) and
  # slot_not_offered (the new time, or a week's other time, or one of several times), one_time_for_series.
  class Propose
    SCOPES = RescheduleRequest::SCOPES
    SERIES_SCOPES = Coach::SeriesChangeOptions::SCOPES

    # starts_at: the new start (a Time, or nil when the app sent none it could read). times: several new
    # starts instead (Times, nil for any the app sent that couldn't be read); one is the same as
    # starts_at. until_on: a Date or nil. weeks: an Array of Hashes, as above (anything else is
    # invalid_date).
    def initialize(coach_profile, lesson, starts_at: nil, times: nil, scope: "this_lesson", until_on: nil, weeks: [], now:)
      @coach = coach_profile
      @lesson = lesson
      @times = times.nil? ? [ starts_at ] : Array(times)
      @starts_at = @times.compact.min
      @scope = scope.presence || "this_lesson"
      @until_on = @scope == "until" ? until_on : nil
      @weeks = weeks || []
      @now = now
    end

    # The waiting RescheduleRequest.
    def call
      refuse("invalid_scope") unless SCOPES.include?(@scope)
      refuse("one_time_for_series") if series_change? && @times.size > 1
      limit = @coach.reschedule_times_for_coach
      raise Requests::Refused.new("too_many_times", Copy.too_many_times(limit)) if limit && @times.size > limit
      # Nobody could answer it while the account of the payer, or of the learner, is switched off.
      Identity::Access.check_people!(@lesson.payer, @lesson.learner&.user)

      CoachLock.with(@coach) do
        @lesson.reload
        series_change? ? check_series_change : check_one_lesson

        ends_at = @starts_at + @lesson.duration_minutes.minutes
        request = RescheduleRequest.create!(lesson: @lesson, requested_by: @coach.user, scope: @scope, status: "waiting",
                                            until_on: @until_on, new_starts_at: @starts_at, new_ends_at: ends_at, created_at: @now)
        @choices&.each { |usual, attributes| request.reschedule_request_weeks.create!(usual_starts_at: usual, **attributes) }
        several = @times.size > 1
        @times.sort.each { request.reschedule_request_times.create!(starts_at: _1, ends_at: _1 + length) } if several
        data = { starts_at: iso(@starts_at), ends_at: iso(ends_at) }
        data[:times] = @times.sort.map { { starts_at: iso(_1), ends_at: iso(_1 + length) } } if several
        data.merge!(scope: @scope, until_on: @until_on&.iso8601) if series_change?
        Notify.record(user: @lesson.payer, kind: "reschedule_proposed", lesson: @lesson, series: @lesson.recurring_series, data: data)
        request
      end
    end

    private

    def series_change? = SERIES_SCOPES.include?(@scope)

    def iso(time) = Coach::LessonCard.iso(time)

    def length = @lesson.duration_minutes.minutes

    # Every time must be one the picker offers as free, and each is offered once.
    def check_one_lesson
      Coach::RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
      refuse("slot_not_offered") if @times.empty? || @times.any?(&:nil?) || @times.uniq.size != @times.size
      @times.each do |time|
        refuse("slot_not_offered") unless Coach::RescheduleOptions.offered?(@coach, @lesson, time, now: @now)
      end
    end

    def check_series_change
      Coach::SeriesChangeOptions.refuse_unless_series_change!(@lesson, @scope, @until_on)
      Coach::RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
      Coach::RescheduleOptions.refuse_if_series_change_waiting!(@lesson, covering_only: false)
      @taken = Series::TakenWeeks.new(@lesson.recurring_series, from_lesson: @lesson, until_on: @until_on, now: @now)
      offered = @starts_at && Coach::SeriesChangeOptions.offered?(@coach, @lesson, @starts_at, scope: @scope, until_on: @until_on, now: @now,
                                                                                                taken_weeks: @taken)
      refuse("slot_not_offered") unless offered

      @choices = week_choices
    end

    # {usual_starts_at => {choice:, new_starts_at:, new_ends_at:}}: the weeks sent, then every other
    # taken week as skip.
    # The other times are checked against one diary shared by all the weeks moved.
    def week_choices
      covered = @taken.weeks.index_by { _1.usual_starts_at.to_date }
      refuse("invalid_date") unless @weeks.is_a?(Array)

      choices = {}
      moves = {}
      @weeks.each do |entry|
        refuse("invalid_date") unless entry.is_a?(Hash)
        entry = entry.with_indifferent_access
        week = covered[parse_date(entry[:date])]
        refuse("invalid_date") unless week && !choices.key?(week.usual_starts_at) && RescheduleRequestWeek::CHOICES.include?(entry[:choice])

        choices[week.usual_starts_at] = { choice: "skip" }
        moves[week.usual_starts_at] = [ week_options(week), parse_time(entry[:starts_at]) ] if entry[:choice] == "move"
      end
      Coach::TakenWeekOptions.share_diary(@coach, moves.values.map(&:first))
      moves.each { |usual, (options, starts_at)| choices[usual] = move(options, starts_at) }
      @taken.for_offset(offset).each do |date|
        choices[covered.fetch(date).usual_starts_at] ||= { choice: "skip" }
      end
      choices.sort.to_h
    end

    def offset = Coach::SeriesChangeOptions.offset_minutes(@lesson, @starts_at)

    def week_options(week)
      Coach::TakenWeekOptions.new(@coach, @lesson, date: week.usual_starts_at.to_date, starts_at: @starts_at, scope: @scope,
                                                   until_on: @until_on, taken_weeks: @taken, now: @now)
    end

    def move(options, starts_at)
      refuse("slot_not_offered") unless options.offered?(starts_at)

      { choice: "move", new_starts_at: starts_at, new_ends_at: starts_at + @lesson.duration_minutes.minutes }
    end

    def parse_date(value)
      return value if value.is_a?(Date)

      Date.iso8601(value) if value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
    rescue Date::Error
      nil
    end

    def parse_time(value)
      return value.in_time_zone if value.is_a?(Time) || value.is_a?(ActiveSupport::TimeWithZone)

      Time.zone.iso8601(value) if value.is_a?(String)
    rescue ArgumentError
      nil
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
