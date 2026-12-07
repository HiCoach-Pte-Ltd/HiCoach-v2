module Coach
  # The coach's notes from the student's previous lesson, which a lesson shows until it has its own
  # (spec, "Coach Home, lesson cards and earnings data, 8 Dec 2026"): "Your previous note" and
  # "Previous note for Marcus".
  #
  # A lesson's own note is nil until the coach writes it, and "" once the coach has emptied it
  # (Lessons::EditDetails), so an emptied note stays empty. The previous lesson is the latest earlier
  # booked lesson with the same student and sport, with this coach, whose note was written or emptied;
  # each of the two notes is looked up on its own. Only a lesson still to come, or under way, shows a
  # previous note: it is a reminder for teaching it.
  class PreviousNotes
    BOOKED_STATUSES = %w[confirmed completed cancelled].freeze

    # text: the note; from: the start of the lesson it was written on.
    Note = Struct.new(:text, :from)

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def private_note = find(:coach_private_note)

    def note_for_student = find(:coach_note_for_student)

    private

    def find(column)
      return unless @lesson[column].nil? && Lesson::OPEN_STATUSES.include?(@lesson.status) && @lesson.ends_at > @now

      earlier = Lesson.where(coach_profile_id: @lesson.coach_profile_id, learner_id: @lesson.learner_id,
                             sport_id: @lesson.sport_id, status: BOOKED_STATUSES)
                      .where("starts_at < ?", @lesson.starts_at).where.not(column => nil)
                      .order(starts_at: :desc).first
      Note.new(earlier[column], earlier.starts_at) if earlier && earlier[column].present?
    end
  end
end
