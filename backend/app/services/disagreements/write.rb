module Disagreements
  # One side's words about a lesson (spec, "Weather reports, coach no-show and contests", Joshua, 11
  # Dec 2026). The first to write opens the disagreement; the other side's words are then its
  # answer, also when both were writing at the same moment. The other side is told
  # (lesson_disagreed, or lesson_disagreement_answered), and sees the words and the files.
  #
  # It counts when it is saved, not when it was sent: the photos and the wait for the lock can take it past the 48
  # hours, and from then on the coach can have withdrawn the pay or closed the account.
  #
  # user: whoever writes; side: "student" (whoever can change the lesson, Family) or "coach". The
  # controller finds the lesson for that side. file_ids: the photos and PDFs uploaded for it (Files).
  #
  # Refused (Requests::Refused): cant_disagree (the 48 hours are over, the lesson hasn't ended, a
  # report still waits, this side has written already, or it is decided; a second call gets this and
  # changes nothing), disagree_text (nothing typed, or more than 1,000 characters), and what Files
  # refuses.
  class Write
    def initialize(lesson, user:, side:, text:, now:, file_ids: [])
      @lesson = lesson
      @user = user
      @side = side
      @text = text.to_s.strip
      @file_ids = file_ids
      @now = now
    end

    # The Disagreement.
    def call
      files = Files.new(@lesson, user: @user, side: @side, now: @now)
      arrived = files.arrived!(@file_ids)
      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        Family.member!(@user, @lesson) if @side == "student"
        raise Requests::Refused.new("cant_disagree", Copy.refusal("cant_disagree")) unless Disagreements.writable?(@lesson, side: @side, now: Time.current)
        raise Requests::Refused.new("disagree_text", Copy.refusal("disagree_text")) unless @text.length.between?(1, Disagreement::MAX_LENGTH)

        disagreement = @lesson.disagreement ? answer(@lesson.disagreement) : open
        files.attach(arrived, disagreement)
        disagreement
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

    def tell(kind) = Disagreements.tell_other_side(@lesson, side: @side, by: @user, kind: kind)
  end
end
