module Coach
  # What the cancel sheet says will happen before the coach cancels: the outcome sentences for this
  # lesson (Cancellations::OutcomeLines), or for this and all later lessons of its series summed
  # (Cancellations::SeriesOutcomeLines). Refuses as Lessons::CancelByCoach would; changes nothing.
  class CancellationPreview
    def initialize(coach_profile, lesson, reason:, scope:, now:)
      @coach = coach_profile
      @lesson = lesson
      @reason = reason.to_s
      @scope = scope.to_s
      @now = now
    end

    # {reason:, scope:, lessons_count:, outcome: [String]}
    def call
      kind = Lessons::CancelByCoach.kind_for(@reason)
      Lessons::CancelByCoach.check!(@lesson, scope: @scope, now: @now)
      lessons = Lessons::CancelByCoach.lessons_for(@lesson, scope: @scope, now: @now)
      cancellations = lessons.map do |lesson|
        [ lesson, Cancellations::Rules.decide(lesson: lesson, kind: kind, now: @now), Lessons::Payment.new(lesson, now: @now) ]
      end

      { reason: @reason, scope: @scope, lessons_count: lessons.size, outcome: outcome(cancellations) }
    end

    private

    def outcome(cancellations)
      coach_connected = @coach.user.calendar_connections.exists?
      student_connected = @lesson.payer.calendar_connections.exists?
      if @scope == "all_later"
        Cancellations::SeriesOutcomeLines.for(cancellations, coach_connected: coach_connected, student_connected: student_connected)
      else
        lesson, decision, payment = cancellations.first
        Cancellations::OutcomeLines.for(lesson: lesson, decision: decision, payment: payment,
                                        coach_connected: coach_connected, student_connected: student_connected)
      end
    end
  end
end
