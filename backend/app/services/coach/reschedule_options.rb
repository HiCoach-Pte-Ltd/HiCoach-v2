module Coach
  # The reschedule picker for one lesson (plan, "Calls made"): seven days of the coach's slots, each
  # slot as long as the lesson (FreeSlots), with the sentences the picker shows. Every date from today
  # to last_date (today + 33: the last day of the page that starts 27 days ahead) is offered; `from`
  # may be any of them, and a page never runs past last_date, so it starts at last_date - 6 at the
  # latest. next_free_date (when none of the seven days has a free slot) and each empty day's next
  # free day are offered dates, so following them is never refused. This class is "This lesson
  # only"; a series change (until, all_later) is SeriesChangeOptions, which builds on it.
  class RescheduleOptions
    DAYS = 7
    LAST_FROM_DAYS = 27
    SCOPES = %w[this_lesson].freeze

    # The last date the picker ever shows.
    def self.last_date(now)
      now.in_time_zone.to_date + LAST_FROM_DAYS + DAYS - 1
    end

    # Whether the picker offers this time as a free slot for moving the lesson. travel_minutes and
    # step_minutes: as Coach::FreeSlots (the student's picker leaves the coach's travel time, and
    # starts on the half hour too).
    def self.offered?(coach_profile, lesson, starts_at, now:, travel_minutes: 0, step_minutes: 60)
      date = starts_at.in_time_zone.to_date
      return false unless (now.in_time_zone.to_date..last_date(now)).cover?(date)

      iso = LessonCard.iso(starts_at)
      FreeSlots.new(coach_profile, date: date, length_minutes: lesson.duration_minutes, now: now, ignore_lesson: lesson,
                                   travel_minutes: travel_minutes, step_minutes: step_minutes)
               .call[:slots].any? { _1[:starts_at] == iso && _1[:state] == "free" }
    end

    # The refusals for a lesson the coach can't move now: not confirmed or started
    # (not_reschedulable), a reschedule request from either side waiting on it, or a series change
    # waiting on an earlier lesson of its series that covers its week (reschedule_waiting).
    def self.refuse_unless_reschedulable!(lesson, now)
      unless lesson.status == "confirmed" && lesson.starts_at > now
        raise ::Requests::Refused.new("not_reschedulable", Copy.lesson_refusal("not_reschedulable", lesson))
      end
      refuse("reschedule_waiting") if lesson.reschedule_requests.exists?(status: "waiting")
      refuse_if_series_change_waiting!(lesson, covering_only: true)
    end

    # reschedule_waiting, named, while a series change waits on a lesson of the lesson's series: any
    # (a series change can't cross another), or with covering_only, one whose weeks include this
    # lesson's (moving it on its own would cross the change).
    def self.refuse_if_series_change_waiting!(lesson, covering_only:)
      return unless series_change_waiting?(lesson, covering_only: covering_only)

      raise ::Requests::Refused.new("reschedule_waiting", Copy.series_change_waiting(lesson.recurring_series))
    end

    # Whether a series change waits on a lesson of the lesson's series (with covering_only, one whose
    # weeks include this lesson's).
    def self.series_change_waiting?(lesson, covering_only:)
      series = lesson.recurring_series
      return false unless series

      waiting = RescheduleRequest.joins(:lesson).where(status: "waiting", scope: SeriesChangeOptions::SCOPES)
                                 .where(lessons: { recurring_series_id: series.id }).includes(:lesson).to_a
      waiting.select! { covers?(_1, lesson) } if covering_only
      waiting.any?
    end

    # Whether a series change covers the lesson's week: after the change's own week, to its until date.
    def self.covers?(request, lesson)
      on = lesson.series_usual_starts_at.in_time_zone.to_date
      on > request.lesson.series_usual_starts_at.in_time_zone.to_date && (request.until_on.nil? || on <= request.until_on)
    end

    def self.refuse(code, message_key = code)
      raise ::Requests::Refused.new(code, Copy.refusal(message_key))
    end

    # from: a Date or nil (lesson_page). travel_minutes and step_minutes: as offered?.
    def initialize(coach_profile, lesson, from: nil, scope: "this_lesson", now: Time.current, travel_minutes: 0, step_minutes: 60)
      @travel_minutes = travel_minutes
      @step_minutes = step_minutes
      @coach = coach_profile
      @lesson = lesson
      @now = now
      @today = now.in_time_zone.to_date
      @first_date = page_first_date
      @last_date = page_last_date
      @from = from || lesson_page
      @scope = scope.presence || "this_lesson"
    end

    # Raises ::Requests::Refused: invalid_scope, not_reschedulable, reschedule_waiting, invalid_date.
    def call
      refuse_unless_offered!
      self.class.refuse("invalid_date", "picker_date") unless (@first_date..@last_date).cover?(@from)

      @diary = FreeSlots::Diary.new(@coach, from: page_start, to: @last_date, except_series: ignore_series, except_lessons: ignore_lessons)
      page = page_start..[ page_start + DAYS - 1, @last_date ].min
      { lesson: LessonCard.call(@lesson),
        scope: @scope,
        scope_line: scope_line,
        pending_line: RescheduleLines.pending(@lesson),
        length_line: RescheduleLines.length_line(@lesson),
        days: page.map { day(_1) },
        next_free_date: (next_free_after(page.last)&.iso8601 unless page.any? { free_on?(_1) }) }
    end

    private

    def refuse_unless_offered!
      self.class.refuse("invalid_scope") unless SCOPES.include?(@scope)
      self.class.refuse_unless_reschedulable!(@lesson, @now)
    end

    def scope_line = RescheduleLines.scope_line(@lesson)

    # A series whose hold takes nothing in the picker: none when moving one lesson.
    def ignore_series = nil

    # Ids of other lessons that take nothing in the picker (they move too): none when moving one lesson.
    def ignore_lessons = []

    # The first and last dates the picker shows.
    def page_first_date = @today
    def page_last_date = self.class.last_date(@now)

    # The week the picker opens on: the one with the lesson's own day, counting weeks from the first date, or the last
    # week for a lesson after it.
    def lesson_page
      day = @lesson.starts_at.in_time_zone.to_date.clamp(@first_date, [ @first_date, @last_date ].max)
      @first_date + ((day - @first_date).to_i / DAYS * DAYS)
    end

    def page_start = [ [ @from, @last_date - (DAYS - 1) ].min, @first_date ].max

    def slots_on(date)
      @slots ||= {}
      @slots[date] ||= day_slots(date)
    end

    def day_slots(date)
      FreeSlots.new(@coach, date: date, length_minutes: @lesson.duration_minutes, now: @now,
                            ignore_lesson: @lesson, diary: @diary, travel_minutes: @travel_minutes, step_minutes: @step_minutes).call
    end

    def free_on?(date) = slots_on(date)[:slots].any? { _1[:state] == "free" }

    # The first offered date after this one with a free slot, or nil.
    def next_free_after(date)
      ((date + 1)..@last_date).find { free_on?(_1) }
    end

    def day(date)
      result = slots_on(date)
      hours = result[:hours]
      empty = hours.any? && !free_on?(date)
      next_free = next_free_after(date) if empty
      { date: date.iso8601,
        day_off: hours.empty?,
        holiday: @diary.holiday_on?(date),
        hours: hours,
        hours_line: RescheduleLines.hours(date, hours.map { [ Time.iso8601(_1[:starts_at]), Time.iso8601(_1[:ends_at]) ] }),
        slots: result[:slots].map { slot(_1) },
        no_free_line: (RescheduleLines.no_free(date) if empty),
        next_free: (next_free && { date: next_free.iso8601, button: RescheduleLines.next_free_button(next_free) }) }
    end

    def slot(slot)
      free = slot[:state] == "free"
      slot.merge(line: RescheduleLines.slot(slot[:state], slot[:learner_name]),
                 button: (RescheduleLines.send_button(Time.iso8601(slot[:starts_at]), @lesson) if free))
    end
  end
end
