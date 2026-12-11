module Disagreements
  # HiCoach's decision on a disagreement (spec, "Weather reports, coach no-show and contests",
  # Joshua, 11 Dec 2026): the lesson and its charge stay as they are. It ends the disagreement, so
  # the coach's pay for the lesson stops waiting. Both sides are told (lesson_disagreement_decided)
  # and read what was typed for them.
  #
  # by: staff named to approve payouts, since it settles what a coach is paid. Giving the money back,
  # or charging it after all, is the next piece.
  #
  # Refused (Admin::Refused): other staff, nothing typed or too much, or it is decided already.
  class Decide
    def initialize(disagreement, decision:, by:, now:)
      @disagreement = disagreement
      @decision = decision.to_s.strip
      @by = by
      @now = now
    end

    # The Disagreement.
    def call
      raise Admin::Refused, "Only staff named to approve payouts can decide: it settles what a coach is paid." unless StaffMember.approves_payouts?(@by)
      unless @decision.length.between?(1, Disagreement::MAX_LENGTH)
        raise Admin::Refused, "Type why, in up to 1,000 characters. The student and the coach both read it."
      end

      @disagreement.with_lock do
        raise Admin::Refused, "That disagreement is decided already." if @disagreement.decided?

        @disagreement.update!(outcome: "unchanged", decision: @decision, decided_by: @by, decided_at: @now)
        lesson = @disagreement.lesson
        [ lesson.coach_profile.user, *StudentHolidays.told(lesson.learner) ].uniq.each do |user|
          Notify.record(user: user, kind: "lesson_disagreement_decided", lesson: lesson, data: { outcome: "unchanged" })
        end
      end
      @disagreement
    end
  end
end
