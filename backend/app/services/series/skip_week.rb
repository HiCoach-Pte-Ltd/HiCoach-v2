module Series
  # A series week that can't happen at its time is skipped (spec, decided 6 Dec 2026): not charged,
  # no credit used, and the student is told and can pick another time for that week.
  module SkipWeek
    # Records the skipped week. When that week's lesson exists and is still open, it is cancelled:
    # week_skipped (free, reserved credits back), or coach_holiday when a coach holiday skips it, or
    # student_holiday when the student's own holiday does (charged inside the window). by: who set the holiday, or the coach who skipped it. The
    # payer is told the week's time, the skip's reason and the week's usual date (week_skipped), for a
    # coach holiday's week too. The one exception is tell: false, which Holidays::Set passes because it
    # tells each payer once itself. A cancelled lesson's waiting reschedule
    # request lapses. A cancellation that gives the coach a penalty point (a coach holiday less than 24
    # hours before the lesson) records it, but not with points: false (staff closed the day: Admin::CoachDays). Skipping a week already skipped changes nothing.
    def self.call(series, usual_starts_at:, reason:, holiday: nil, student_holiday: nil, by: nil, tell: true, points: true, now:)
      CoachLock.with(series.coach_profile) do
        occurrences = Occurrences.new(series)
        occurrence = occurrences.for_usual(usual_starts_at)
        raise ArgumentError, "#{usual_starts_at} is not a week of the series" unless occurrence

        week = SeriesWeek.find_or_initialize_by(recurring_series: series, usual_starts_at: occurrence.usual_starts_at)
        next week if week.persisted? && week.status == "skipped"

        lesson = occurrences.lesson_for(occurrence)
        lesson = nil unless lesson && Lesson::OPEN_STATUSES.include?(lesson.status)
        cancel(lesson, holiday: holiday, student_holiday: student_holiday, by: by, points: points, now: now) if lesson

        week.update!(status: "skipped", reason: reason, starts_at: nil, ends_at: nil,
                     lesson: lesson || week.lesson, coach_holiday: holiday)
        # A week skipped because its new time is taken had its lesson at the old one.
        starts_at, ends_at = (lesson || occurrence).then { [ _1.starts_at.in_time_zone, _1.ends_at.in_time_zone ] }
        if tell
          Notify.record(user: series.payer, kind: "week_skipped", lesson: lesson, series: series,
                        data: { date: starts_at.to_date.iso8601, starts_at: starts_at.iso8601,
                                ends_at: ends_at.iso8601, reason: reason,
                                usual_date: occurrence.usual_starts_at.to_date.iso8601 })
        end
        week
      end
    end

    # Cancels one lesson as a skipped week, or, for a coach holiday, as a lesson in it (the holiday sets
    # the 24-hour point's clock), or, for a student's holiday, as the student's own cancellation (no
    # point): the cancellation, the lesson's status, its waiting reschedules and the
    # penalty point. Holidays::Set uses it for a lesson that belongs to no series too. Run it inside the
    # coach's lock.
    def self.cancel(lesson, holiday:, now:, student_holiday: nil, by: nil, points: true)
      kind = if holiday then "coach_holiday"
      elsif student_holiday then "student_holiday"
      else "week_skipped"
      end
      decision = Cancellations::Rules.decide(lesson: lesson, kind: kind, now: now, set_at: holiday&.set_at || now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window, cancelled_at: now,
                           coach_holiday: holiday, student_holiday: student_holiday,
                           cancelled_by: holiday ? lesson.coach_profile.user : by)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: now)
      return unless points && decision.penalty_reason

      PenaltyPoint.create!(coach_profile: lesson.coach_profile, lesson: lesson, reason: decision.penalty_reason, given_at: now)
    end
  end
end
