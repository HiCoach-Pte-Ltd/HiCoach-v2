module Lessons
  # The coach cancels a lesson (spec, "Cancellations: Coach cancels" and "Coach journeys: rules decided
  # 6 Dec 2026"), for weather, because the student asked, or for another reason; this lesson only, or,
  # for a series lesson, this and all later lessons, which ends the series.
  #
  # Each lesson cancelled gets a Cancellation with the decision of Cancellations::Rules (cancelled by
  # the coach), a penalty point when the rules give one (reason Other, less than 24 hours away: one per
  # lesson), its waiting reschedule requests lapsed, and a lesson_cancelled_by_coach notification to
  # the payer. Cancelling one series lesson frees that week: its lesson row decides, so nothing else
  # is recorded. "All later" cancels every open lesson of the series from this lesson's week on that
  # has not started, and sets the series cancelled, so it holds no time and creates no more weeks.
  #
  # Refused (Requests::Refused): invalid_reason, invalid_scope (all_later on a lesson with no active series),
  # not_cancellable (not confirmed or waiting for the student, or started; a second call gets this and
  # changes nothing). "All later" also lapses a waiting series change on an earlier lesson that covers
  # this lesson's week.
  class CancelByCoach
    # The cancel sheet's reasons => Cancellations::Rules kinds.
    KINDS = { "weather" => "coach_weather", "student_asked" => "coach_student_asked", "other" => "coach_other" }.freeze
    SCOPES = %w[this_lesson all_later].freeze
    CANCELLABLE_STATUSES = %w[confirmed waiting_for_student].freeze

    # The Rules kind for a reason, or invalid_reason.
    def self.kind_for(reason)
      KINDS.fetch(reason.to_s) { raise ::Requests::Refused.new("invalid_reason", Copy.refusal("invalid_reason")) }
    end

    # Checks the scope and that the lesson can be cancelled now; refuses otherwise.
    def self.check!(lesson, scope:, now:)
      unless SCOPES.include?(scope) && (scope == "this_lesson" || lesson.recurring_series&.status == "active")
        raise ::Requests::Refused.new("invalid_scope", Copy.refusal("cancel_scope"))
      end
      return if CANCELLABLE_STATUSES.include?(lesson.status) && lesson.starts_at > now

      raise ::Requests::Refused.new("not_cancellable", Copy.refusal("not_cancellable"))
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

    def initialize(coach_profile, lesson, reason:, scope:, now:)
      @coach = coach_profile
      @lesson = lesson
      @reason = reason.to_s
      @scope = scope.to_s
      @now = now
    end

    # The lessons cancelled.
    def call
      kind = self.class.kind_for(@reason)
      CoachLock.with(@coach) do
        @lesson.reload
        self.class.check!(@lesson, scope: @scope, now: @now)

        lessons = self.class.lessons_for(@lesson, scope: @scope, now: @now)
        lessons.each { cancel(_1, kind) }
        end_series if @scope == "all_later"
        lessons
      end
    end

    private

    # The series ends: it holds no more time and creates no more weeks. A series change still waiting
    # whose weeks include this lesson's has nothing left to change, so it lapses (no notification, as
    # Reschedules::LapseWaiting); one-lesson requests and periods ending before this week stay.
    def end_series
      series = @lesson.recurring_series
      series.update!(status: "cancelled")
      RescheduleRequest.joins(:lesson).includes(:lesson)
                       .where(status: "waiting", scope: Coach::SeriesChangeOptions::SCOPES, lessons: { recurring_series_id: series.id })
                       .select { Coach::RescheduleOptions.covers?(_1, @lesson) }
                       .each { _1.update!(status: "lapsed", updated_at: @now) }
    end

    def cancel(lesson, kind)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: kind, now: @now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: @coach.user)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: @now)
      if decision.penalty_reason
        PenaltyPoint.create!(coach_profile: @coach, lesson: lesson, reason: decision.penalty_reason, given_at: @now)
      end
      Notify.record(user: lesson.payer, kind: "lesson_cancelled_by_coach", lesson: lesson, series: lesson.recurring_series,
                    data: { reason: decision.reason, starts_at: lesson.starts_at.in_time_zone.iso8601,
                            ends_at: lesson.ends_at.in_time_zone.iso8601, scope: @scope })
    end
  end
end
