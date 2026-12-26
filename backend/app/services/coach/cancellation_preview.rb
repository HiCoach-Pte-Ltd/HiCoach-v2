module Coach
  # What the cancel sheet says will happen before the coach cancels: the outcome sentences for this
  # lesson (Cancellations::OutcomeLines), or for this and all future lessons of its series summed
  # (Cancellations::SeriesOutcomeLines), after the line that says the weekly lesson stops. Refuses as
  # Lessons::CancelByCoach would; changes nothing.
  class CancellationPreview
    def initialize(coach_profile, lesson, reason:, scope:, now:)
      @coach = coach_profile
      @lesson = lesson
      @reason = reason.to_s
      @scope = scope.to_s
      @now = now
    end

    # {reason:, scope:, starts_at:, lessons_count:, note_needed:, outcome: [String], shown:}. reason is nil for a lesson
    # link being withdrawn; note_needed is always false: since 9 Dec 2026 no reason needs a typed note. shown goes back
    # with the press (Lessons::CancelByCoach).
    def call
      Lessons::CancelByCoach.check!(@lesson, scope: @scope, now: @now)
      kind = Lessons::CancelByCoach.kind_for(@lesson, @reason, scope: @scope, now: @now)
      lessons = Lessons::CancelByCoach.lessons_for(@lesson, scope: @scope, now: @now)
      cancellations = lessons.map do |lesson|
        [ lesson, Cancellations::Rules.decide(lesson: lesson, kind: kind, now: @now), Lessons::Payment.new(lesson, now: @now) ]
      end

      { reason: (@reason unless Lessons::CancelByCoach.withdraw?(@lesson)), scope: @scope,
        starts_at: @lesson.starts_at.in_time_zone.iso8601, lessons_count: lessons.size,
        note_needed: false, outcome: outcome(cancellations),
        shown: Lessons::CancelByCoach.shown(@lesson, lessons, kind: kind, now: @now) }
    end

    private

    def outcome(cancellations)
      # Only a confirmed lesson is in anyone's calendar: a link taken back leaves none.
      booked = !Lessons::CancelByCoach.withdraw?(@lesson)
      coach_connected = booked && @coach.user.calendar_connections.exists?
      student_connected = booked && (@lesson.payer&.calendar_connections&.exists? || false)
      calendars = { coach_connected: coach_connected, student_connected: student_connected,
                    google: CalendarConnection.all_google?([ @coach.user, @lesson.payer ]) }
      if @scope == "all_later"
        [ stops_line, *Cancellations::SeriesOutcomeLines.for(cancellations, **calendars) ]
      else
        lesson, decision, payment = cancellations.first
        Cancellations::OutcomeLines.for(lesson: lesson, decision: decision, payment: payment, **calendars)
      end
    end

    # The lessons counted after it are only the ones made so far, so the end of the series is said first,
    # as the student's page says it (Student::CancelPage).
    def stops_line
      pattern = RescheduleLines.pattern_start(@lesson)
      "#{Copy.first_name(@lesson.learner.name).upcase_first}'s weekly lesson on #{Copy.weekday_plural(pattern.to_date.cwday)} at " \
        "#{Copy.time(pattern)} stops, and you can give the time to someone else."
    end
  end
end
