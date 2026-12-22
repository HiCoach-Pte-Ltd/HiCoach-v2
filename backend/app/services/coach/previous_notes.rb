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
  #
  # The student's page of the lesson shows the note for the student the same way (Student::LessonPage), and
  # never the private one.
  #
  # The lesson cards on Home and Schedule show the previous private note too (Joshua, 8 Dec 2026);
  # private_for reads it for a whole list in one query.
  class PreviousNotes
    BOOKED_STATUSES = %w[confirmed completed cancelled].freeze

    # text: the note; from: the start of the lesson it was written on; lesson: that lesson (not in private_for's
    # list).
    Note = Struct.new(:text, :from, :lesson)

    # The previous private note of each lesson that shows one: { lesson id => Note }.
    def self.private_for(lessons, now:)
      wanting = lessons.select { new(_1, now: now).shows_previous?(:coach_private_note) }
      return {} if wanting.empty?

      earlier = Lesson.where(coach_profile_id: wanting.map(&:coach_profile_id).uniq, learner_id: wanting.map(&:learner_id).uniq,
                             status: BOOKED_STATUSES)
                      .where("starts_at < ?", wanting.map(&:starts_at).max).where.not(coach_private_note: nil)
                      .order(starts_at: :desc)
                      .pluck(:coach_profile_id, :learner_id, :sport_id, :starts_at, :coach_private_note)
      wanting.filter_map do |lesson|
        _, _, _, starts_at, note = earlier.find do |coach_id, learner_id, sport_id, at, _|
          coach_id == lesson.coach_profile_id && learner_id == lesson.learner_id && sport_id == lesson.sport_id && at < lesson.starts_at
        end
        [ lesson.id, Note.new(note, starts_at) ] if note.present?
      end.to_h
    end

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def private_note = find(:coach_private_note)

    def note_for_student = find(:coach_note_for_student)

    # Whether the lesson shows a previous note in place of this one: it has none of its own, and it
    # is still to come or under way.
    def shows_previous?(column)
      @lesson[column].nil? && Lesson::OPEN_STATUSES.include?(@lesson.status) && @lesson.ends_at > @now
    end

    private

    def find(column)
      return unless shows_previous?(column)

      earlier = Lesson.where(coach_profile_id: @lesson.coach_profile_id, learner_id: @lesson.learner_id,
                             sport_id: @lesson.sport_id, status: BOOKED_STATUSES)
                      .where("starts_at < ?", @lesson.starts_at).where.not(column => nil)
                      .order(starts_at: :desc).first
      Note.new(earlier[column], earlier.starts_at, earlier) if earlier && earlier[column].present?
    end
  end
end
