module Lessons
  # The student, or the parent who pays, cancels a booked lesson on their own pages (spec,
  # "Cancellations: Student cancels", "Recurring lessons" and "Student side, 8 Dec 2026"): this
  # lesson only, or, for a lesson of a weekly series, this and all future lessons, which ends the
  # series.
  #
  # Each lesson cancelled gets a Cancellation with the decision of Cancellations::Rules (kind
  # student): free before the coach's cancellation window closes, charged in full inside it. That
  # holds for every lesson of an ended series too, each by its own window ("Series cancellations and
  # holidays"). The card is charged from its hold, or the hold released, by the checks that already
  # do so for any cancellation (CardChargesJob, CardHoldsJob). Waiting reschedule requests on a
  # cancelled lesson lapse. No penalty point: the coach did nothing.
  #
  # The coach is told once (lesson_cancelled_by_student), with every lesson cancelled, which of them
  # are charged, and the student's note if they typed one. A student who ends a series is told too
  # (series_cancelled_by_student).
  #
  # Refused (Requests::Refused): invalid_scope (all_later on a lesson with no active series),
  # not_cancellable (not booked, or started; a second call gets this and changes nothing),
  # reason_needed (a note over 300 characters).
  class CancelByStudent
    KIND = "student".freeze
    SCOPES = CancelByCoach::SCOPES
    NOTE_MAX_LENGTH = CancelByCoach::NOTE_MAX_LENGTH

    # Whether the payer can cancel this lesson now: booked, and not started.
    def self.cancellable?(lesson, now:)
      lesson.status == "confirmed" && lesson.starts_at > now
    end

    # Whether "this and all future lessons" is offered: the lesson belongs to a running series.
    def self.series?(lesson)
      lesson.recurring_series&.status == "active"
    end

    # Checks the scope and that the lesson can be cancelled now; refuses otherwise.
    def self.check!(lesson, scope:, now:)
      unless SCOPES.include?(scope) && (scope == "this_lesson" || series?(lesson))
        raise ::Requests::Refused.new("invalid_scope", Copy.refusal("cancel_scope"))
      end
      return if cancellable?(lesson, now: now)

      raise ::Requests::Refused.new("not_cancellable", Copy.refusal("not_cancellable"))
    end

    # The lessons a cancellation covers, in order (as the coach's: CancelByCoach.lessons_for).
    def self.lessons_for(lesson, scope:, now:)
      CancelByCoach.lessons_for(lesson, scope: scope, now: now)
    end

    # user: the login that pays for the lesson, or another parent of the child it is for (Family).
    # A late cancellation is charged to the one who pays, whoever cancels; they are told
    # (lesson_changed_by_parent).
    def initialize(user, lesson, scope:, now:, note: nil)
      @user = user
      @lesson = lesson
      @scope = scope.to_s.presence || "this_lesson"
      @note = note.to_s.squish.presence
      @now = now
    end

    # The lessons cancelled.
    def call
      raise ArgumentError, "only the lesson's family cancels it as the student" unless Family.member?(@user, @lesson)

      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        self.class.check!(@lesson, scope: @scope, now: @now)
        if @note && @note.length > NOTE_MAX_LENGTH
          raise ::Requests::Refused.new("reason_needed", Copy.refusal("reason_too_long"))
        end

        lessons = self.class.lessons_for(@lesson, scope: @scope, now: @now)
        decisions = lessons.map { cancel(_1) }
        CancelByCoach.end_series!(@lesson, now: @now) if @scope == "all_later"
        notify(lessons, decisions)
        lessons
      end
    end

    private

    def cancel(lesson)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: KIND, now: @now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: @user, note: @note)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: @now)
      decision
    end

    def notify(lessons, decisions)
      data = { starts_at: iso(@lesson.starts_at), ends_at: iso(@lesson.ends_at), scope: @scope,
               lessons: lessons.zip(decisions).map { |lesson, decision|
                 { starts_at: iso(lesson.starts_at), ends_at: iso(lesson.ends_at), charged: decision.charged }
               } }
      data[:note] = @note if @note
      series = @lesson.recurring_series
      Notify.record(user: @lesson.coach_profile.user, kind: "lesson_cancelled_by_student", lesson: @lesson, series: series, data: data)
      Family.tell_payer(@lesson, by: @user, change: "cancelled", data: data.except(:note))
      return unless @scope == "all_later"

      Notify.record(user: @user, kind: "series_cancelled_by_student", lesson: @lesson, series: series, data: data.except(:note))
    end

    def iso(time) = time.in_time_zone.iso8601
  end
end
