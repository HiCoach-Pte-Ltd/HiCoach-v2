module Disagreements
  # One side's words about a lesson (spec, "Weather reports, coach no-show and contests", Joshua, 11
  # Dec 2026). The first to write opens the disagreement; the other side's words are then its
  # answer, also when both were writing at the same moment. The other side is told
  # (lesson_disagreed, or lesson_disagreement_answered), and sees the words.
  #
  # user: whoever writes; side: "student" (whoever can change the lesson, Family) or "coach". The
  # controller finds the lesson for that side.
  #
  # Refused (Requests::Refused): cant_disagree (the 48 hours are over, the lesson hasn't ended, a
  # report still waits, this side has written already, or it is decided; a second call gets this and
  # changes nothing), disagree_text (nothing typed, or more than 1,000 characters).
  class Write
    def initialize(lesson, user:, side:, text:, now:)
      @lesson = lesson
      @user = user
      @side = side
      @text = text.to_s.strip
      @now = now
    end

    # The Disagreement.
    def call
      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        raise Requests::Refused.new("cant_disagree", Copy.refusal("cant_disagree")) unless Disagreements.writable?(@lesson, side: @side, now: @now)
        raise Requests::Refused.new("disagree_text", Copy.refusal("disagree_text")) unless @text.length.between?(1, Disagreement::MAX_LENGTH)

        @lesson.disagreement ? answer(@lesson.disagreement) : open
      end
    end

    private

    def open
      disagreement = Disagreement.create!(lesson: @lesson, side: @side, opened_by: @user, opened_at: @now, reason: @text)
      tell("lesson_disagreed")
      disagreement
    end

    def answer(disagreement)
      disagreement.update!(reply: @text, replied_by: @user, replied_at: @now)
      tell("lesson_disagreement_answered")
      disagreement
    end

    def tell(kind)
      told = @side == "coach" ? StudentHolidays.told(@lesson.learner) : [ @lesson.coach_profile.user ]
      told.each { Notify.record(user: _1, kind: kind, lesson: @lesson, data: { by: @user.name }) }
    end
  end
end
