module LessonLinks
  # A lesson link closes at the lesson's end time if nobody has confirmed it (spec, "When links close");
  # a series link at its first lesson's end. Its page then says it closed and suggests asking the coach
  # for a new one. The coach is told once for the link (link_expired); the student isn't, unless their card was
  # charged early for it (MoneyBack). Each link closes in its own CoachLock and is checked again once locked; one that
  # fails is reported and the others still close.
  class Expire
    def initialize(now:)
      @now = now
    end

    # Returns the lessons closed.
    def call
      due.flat_map do |lesson|
        CoachLock.with(lesson.coach_profile) do
          lesson.reload
          next [] unless lesson.status == "waiting_for_student" && lesson.ends_at <= @now

          weekly = lesson.recurring_series&.status == "waiting_for_student"
          Close.call(lesson, kind: "no_answer_from_student", now: @now).tap { tell_coach(lesson, weekly) }
        end
      rescue StandardError => e
        Rails.error.report(e, context: { expire_link: lesson.id })
        []
      end
    end

    private

    # weekly: the link was for the weekly lesson itself, not for one week of it (Series::WeekAsLink).
    def tell_coach(lesson, weekly)
      Notify.record(user: lesson.coach_profile.user, kind: "link_expired", lesson: (lesson unless weekly),
                    series: lesson.recurring_series,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, weekly: weekly,
                            student_name: lesson.payer&.name || (lesson.learner.name unless lesson.learner.name == Create::NEW_STUDENT) }.compact)
    end

    # One lesson per link: a series link's soonest waiting lesson stands for the whole link.
    def due
      Lesson.where(status: "waiting_for_student").where("ends_at <= ?", @now).order(:starts_at, :id).includes(:coach_profile)
            .to_a.uniq { _1.recurring_series_id || _1.id }
    end
  end
end
