module LessonLinks
  # A lesson link closes at the lesson's end time if nobody has confirmed it (spec, "When links close");
  # a series link at its first lesson's end. Its page then says it closed and suggests asking the coach
  # for a new one. Nobody is told: the coach sees it under Cancelled. Each link closes in its own
  # CoachLock and is checked again once locked; one that fails is reported and the others still close.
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

          Close.call(lesson, kind: "no_answer_from_student", now: @now)
        end
      rescue StandardError => e
        Rails.error.report(e, context: { expire_link: lesson.id })
        []
      end
    end

    private

    # One lesson per link: a series link's soonest waiting lesson stands for the whole link.
    def due
      Lesson.where(status: "waiting_for_student").where("ends_at <= ?", @now).order(:starts_at, :id).includes(:coach_profile)
            .to_a.uniq { _1.recurring_series_id || _1.id }
    end
  end
end
