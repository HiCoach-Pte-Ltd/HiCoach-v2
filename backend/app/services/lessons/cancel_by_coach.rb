module Lessons
  # The coach cancels a lesson (spec, "Cancellations: Coach cancels", "Coach journeys: rules decided
  # 6 Dec 2026" and "Decisions from the plan review, 7 Dec 2026"), for weather, because the student
  # asked, or for another reason; this lesson only, or, for a series lesson, this and all later
  # lessons, which ends the series.
  #
  # Each lesson cancelled gets a Cancellation with the decision of Cancellations::Rules (cancelled by
  # the coach), a penalty point when the rules give one (reason Other, less than 24 hours away: one per
  # lesson) and its waiting reschedule requests lapsed. The payer gets one lesson_cancelled_by_coach
  # notification, listing every lesson cancelled. Cancelling one series lesson frees that week: its
  # lesson row decides, so nothing else is recorded. "All later" cancels every open lesson of the series
  # from this lesson's week on that has not started, and sets the series cancelled, so it holds no time
  # and creates no more weeks.
  #
  # Reasons (CancelByCoach.reasons_for): Weather cancels one lesson only, and only from 2 hours before
  # it starts. The student asked, and Other (the coach can't make it), take an optional detail
  # (Cancellation::DETAILS: can't make it, family emergency, unwell; Joshua, 9 Dec 2026) and an
  # optional typed note, which the student and HiCoach see. A lesson link the student has not
  # accepted (waiting_for_student) is withdrawn instead: no reason, no charge, no penalty point.
  #
  # The app sends back what the sheet said would happen (shown, from Coach::CancellationPreview). When that has changed
  # since (the free time ran out, the lesson is less than 24 hours away by now, it was moved), nothing is cancelled.
  #
  # Refused (Requests::Refused): shown_changed, invalid_reason (not a reason this lesson and scope can be cancelled
  # for now, or a detail that isn't one), reason_needed (a note over 300 characters), invalid_scope (all_later on a lesson with no active
  # series), not_cancellable (not confirmed or waiting for the student, or started; a second call gets
  # this and changes nothing). "All later" also lapses a waiting series change on an earlier lesson
  # that covers this lesson's week.
  class CancelByCoach
    # The cancel sheet's reasons => Cancellations::Rules kinds.
    KINDS = { "weather" => "coach_weather", "student_asked" => "coach_student_asked", "other" => "coach_other" }.freeze
    WITHDRAW_KIND = "link_withdrawn".freeze
    SCOPES = %w[this_lesson all_later].freeze
    CANCELLABLE_STATUSES = %w[confirmed waiting_for_student].freeze
    NOTE_MAX_LENGTH = 300

    # A lesson link the student has not accepted is withdrawn, not cancelled for a reason.
    def self.withdraw?(lesson)
      lesson.status == "waiting_for_student"
    end

    # The reasons the cancel sheet offers for this lesson and scope, in the sheet's order: none for a
    # link being withdrawn; Weather only for one lesson, from 2 hours before it starts.
    def self.reasons_for(lesson, scope:, now:)
      return [] if withdraw?(lesson)

      weather = scope == "this_lesson" && Cancellations::Rules.weather_open?(lesson, now: now)
      [ ("weather" if weather), "student_asked", "other" ].compact
    end

    # The Rules kind for a reason on this lesson and scope, or invalid_reason with the sentence that
    # says why. A link being withdrawn takes no reason: whatever is sent is ignored.
    def self.kind_for(lesson, reason, scope:, now:)
      return WITHDRAW_KIND if withdraw?(lesson)

      reason = reason.to_s
      return KINDS.fetch(reason) if reasons_for(lesson, scope: scope, now: now).include?(reason)

      message = if reason.empty? then "link_accepted"
      elsif reason != "weather" then "invalid_reason"
      elsif scope == "all_later" then "weather_all_later"
      else "weather_too_early"
      end
      raise ::Requests::Refused.new("invalid_reason", Copy.refusal(message))
    end

    # Whether "this and all future lessons" can be asked from this lesson: a lesson of a running
    # series, but not a week sent as a lesson link nobody accepted, which is only taken back.
    def self.all_later?(lesson) = lesson.recurring_series&.status == "active" && !withdraw?(lesson)

    # Checks the scope and that the lesson can be cancelled now; refuses otherwise. A lesson cancelled already says so
    # whatever the scope: its weekly lesson may have stopped with it.
    def self.check!(lesson, scope:, now:)
      unless SCOPES.include?(scope) && (scope == "this_lesson" || lesson.status == "cancelled" || all_later?(lesson))
        raise ::Requests::Refused.new("invalid_scope", Copy.refusal("cancel_scope"))
      end
      return if CANCELLABLE_STATUSES.include?(lesson.status) && lesson.starts_at > now

      raise ::Requests::Refused.new("not_cancellable", Copy.lesson_refusal("not_cancellable", lesson))
    end

    # The lessons a cancellation covers, in order: this lesson; for all_later also every later week's
    # lesson of its series that is still open and has not started.
    def self.lessons_for(lesson, scope:, now:)
      return [ lesson ] if scope == "this_lesson"

      later = Lesson.where(recurring_series_id: lesson.recurring_series_id, status: CANCELLABLE_STATUSES)
                    .where("series_usual_starts_at > ?", lesson.series_usual_starts_at)
                    .where("starts_at > ?", now)
                    .order(:series_usual_starts_at).to_a
      [ lesson, *later ]
    end

    # What cancelling these lessons now does, to compare and never to show: when the lesson is, how many are cancelled
    # and charged, the credit and card money taken, the credit given for weather, the penalty points, the credit that goes
    # back, and how many are owed, as no card can pay.
    def self.shown(lesson, lessons, kind:, now:)
      decisions = lessons.map { Cancellations::Rules.decide(lesson: _1, kind: kind, now: now) }
      charged, free = lessons.zip(decisions).partition { |_, decision| decision.charged }
      payments = charged.map { |one, _| Payment.new(one, now: now) }
      freed = free.map { |one, _| Credits.freed_by_cancelling(one, now: now) }
      credit_minutes = payments.sum(&:credit_minutes) + freed.sum(&:expired_minutes)
      [ lesson.starts_at.to_i, lessons.size, charged.size, credit_minutes, payments.sum(&:no_trip_card_cents),
        decisions.sum(&:credit_back_minutes), decisions.count(&:penalty_reason),
        "#{freed.sum { _1.back.minutes }}#{Payments::TakenEarly.mark(free.map(&:first))}",
        payments.count { _1.no_trip_card_cents.positive? && _1.no_card? } ].join("-")
    end

    # The lesson's series ends from this lesson on ("all later", by the coach or the student): it
    # holds no more time and creates no more weeks. A series change still waiting
    # whose weeks include this lesson's has nothing left to change, so it lapses (no notification, as
    # Reschedules::LapseWaiting); one-lesson requests and periods ending before this week stay.
    # Run it inside the coach's lock.
    def self.end_series!(lesson, now:)
      series = lesson.recurring_series
      series.update!(status: "cancelled")
      RescheduleRequest.joins(:lesson).includes(:lesson)
                       .where(status: "waiting", scope: Coach::SeriesChangeOptions::SCOPES, lessons: { recurring_series_id: series.id })
                       .select { Coach::RescheduleOptions.covers?(_1, lesson) }
                       .each { _1.update!(status: "lapsed", updated_at: now) }
    end

    # The reasons a detail can go with.
    DETAIL_KINDS = %w[coach_student_asked coach_other].freeze

    def initialize(coach_profile, lesson, reason:, scope:, now:, note: nil, detail: nil, shown: nil)
      @coach = coach_profile
      @lesson = lesson
      @reason = reason.to_s
      @scope = scope.to_s
      @note = note.to_s.squish.presence
      @detail = detail.to_s.presence
      @shown = shown
      @now = now
    end

    # The lessons cancelled.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        self.class.check!(@lesson, scope: @scope, now: @now)
        kind = self.class.kind_for(@lesson, @reason, scope: @scope, now: @now)
        lessons = self.class.lessons_for(@lesson, scope: @scope, now: @now)
        check_shown!(lessons, kind)
        return withdraw_link if kind == WITHDRAW_KIND

        note = note_for(kind)
        detail = detail_for(kind)

        decisions = lessons.map { cancel(_1, kind, note, detail) }
        self.class.end_series!(@lesson, now: @now) if @scope == "all_later"
        notify(lessons, decisions.first, kind, note, detail)
        lessons
      end
    end

    private

    def check_shown!(lessons, kind)
      return unless @shown

      now = self.class.shown(@lesson, lessons, kind: kind, now: @now)
      # What was read to compare is old once the lessons are cancelled. LessonLinks::Close does that on copies of its own.
      lessons.each { _1.card_payments.reset }
      moved = @shown.split("-").first != now.split("-").first
      Shown.check!(@shown, now, moved ? Copy.moved_since(@lesson.starts_at) : Copy.refusal("cancel_changed"))
    end

    # A link taken back closes whole: a series link with every week it has waiting (LessonLinks::Close).
    def withdraw_link
      lessons = LessonLinks::Close.call(@lesson, kind: WITHDRAW_KIND, now: @now, by: @coach.user, told: @lesson.payer)
      notify(lessons, Cancellations::Rules.decide(lesson: @lesson, kind: WITHDRAW_KIND, now: @now), WITHDRAW_KIND, nil, nil)
      lessons
    end

    # The coach's own words, optional, for the student asked and Other; weather keeps no note.
    def note_for(kind)
      return unless DETAIL_KINDS.include?(kind) && @note
      raise ::Requests::Refused.new("reason_needed", Copy.refusal("reason_too_long")) if @note.length > NOTE_MAX_LENGTH
      BlockedWords.check!(@note, code: "reason_needed")

      @note
    end

    # The detail picked, optional, for the student asked and Other; weather keeps none.
    def detail_for(kind)
      return unless DETAIL_KINDS.include?(kind) && @detail
      raise ::Requests::Refused.new("invalid_reason", Copy.refusal("invalid_reason")) unless Cancellation::DETAILS.include?(@detail)

      @detail
    end

    # The decision recorded.
    def cancel(lesson, kind, note, detail)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: kind, now: @now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: @coach.user, note: note, detail: detail)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: @now)
      if decision.penalty_reason
        PenaltyPoint.create!(coach_profile: @coach, lesson: lesson, reason: decision.penalty_reason, given_at: @now)
      end
      decision
    end

    # One notification to the payer, on the lesson the coach cancelled from, listing every lesson
    # cancelled (one for "this lesson", several for "all later"), with the coach's note when there is one.
    def notify(lessons, decision, kind, note, detail)
      data = { reason: decision.reason, starts_at: @lesson.starts_at.in_time_zone.iso8601,
               ends_at: @lesson.ends_at.in_time_zone.iso8601, scope: @scope,
               lessons: lessons.map { { starts_at: _1.starts_at.in_time_zone.iso8601, ends_at: _1.ends_at.in_time_zone.iso8601 } } }
      data[:note] = note if note
      data[:detail] = detail if detail
      data[:link_withdrawn] = true if kind == WITHDRAW_KIND
      # A link no one has claimed has no one to tell.
      return unless @lesson.payer

      Notify.record(user: @lesson.payer, kind: "lesson_cancelled_by_coach", lesson: @lesson, series: @lesson.recurring_series, data: data)
      # A link no parent has accepted was never a booked lesson.
      OtherParents.tell_of("cancelled", @lesson, weekly: @scope == "all_later" || nil) unless data[:link_withdrawn]
    end
  end
end
