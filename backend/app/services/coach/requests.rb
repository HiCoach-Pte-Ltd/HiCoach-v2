module Coach
  # The coach's Requests screen: everything waiting for an answer, oldest first.
  #   booking    a lesson waiting for the coach (not one that belongs to a series request)
  #   series     a repeating lesson waiting for the coach; it has no lesson yet, so its card is the first one
  #   reschedule a student asking to move a lesson that is booked
  class Requests
    # How many requests wait; the Home and Schedule screens show this number.
    def self.waiting_count(coach)
      waiting_bookings(coach).count + waiting_series(coach).count + waiting_reschedules(coach).count
    end

    # The three selections below are the only definition of "waiting": the list and the count both use them.
    # A waiting lesson that belongs to a waiting series is the series request, not a booking of its own.
    def self.waiting_bookings(coach)
      Lesson.where(coach_profile: coach).waiting_for_coach.where(
        "recurring_series_id IS NULL OR recurring_series_id NOT IN (SELECT id FROM recurring_series WHERE status = 'waiting_for_coach')"
      )
    end

    def self.waiting_series(coach)
      RecurringSeries.where(coach_profile: coach, status: "waiting_for_coach")
    end

    def self.waiting_reschedules(coach)
      RescheduleRequest.where(status: "waiting", lesson: Lesson.where(coach_profile: coach))
    end

    Entry = Struct.new(:kind, :made_at, :learner, :starts_at, :ends_at, :card, :note, :series, keyword_init: true)

    def initialize(coach_profile)
      @coach = coach_profile
    end

    def call
      entries = (bookings + series_requests + reschedules).sort_by { [ _1.made_at, _1.card[:id] ] }
      { requests: entries.map { present(_1, entries) } }
    end

    private

    def bookings
      self.class.waiting_bookings(@coach)
          .includes(:learner, :payer, :recurring_series, :cancellation, :reschedule_requests)
          .map do |lesson|
        Entry.new(kind: "booking", made_at: lesson.created_at, learner: lesson.learner,
                  starts_at: lesson.starts_at, ends_at: lesson.ends_at, card: LessonCard.call(lesson),
                  note: lesson.student_note_for_coach, series: nil)
      end
    end

    def series_requests
      self.class.waiting_series(@coach).includes(:learner, :payer).map do |series|
        card = LessonCard.for_series(series)
        Entry.new(kind: "series", made_at: series.created_at, learner: series.learner,
                  starts_at: series.first_starts_at, ends_at: series.first_starts_at + series.duration_minutes.minutes,
                  card: card, note: series.student_note_for_coach, series: card[:series])
      end
    end

    def reschedules
      self.class.waiting_reschedules(@coach)
                       .includes(lesson: [ :learner, :payer, :recurring_series, :cancellation, :reschedule_requests ])
                       .map do |request|
        lesson = request.lesson
        Entry.new(kind: "reschedule", made_at: request.created_at, learner: lesson.learner,
                  starts_at: request.new_starts_at, ends_at: request.new_ends_at, card: LessonCard.call(lesson),
                  note: request.student_note_for_coach, series: nil)
      end
    end

    def present(entry, all)
      { kind: entry.kind, lesson: entry.card, learner_photo_url: entry.learner.photo_url,
        student_note: entry.note.presence, series: entry.series, also_requested_by: also_requested_by(entry, all) }
    end

    # The other learners with a request waiting for a time that overlaps this one by at least a minute.
    def also_requested_by(entry, all)
      all.select { _1 != entry && _1.learner != entry.learner && overlap?(_1, entry) }.map { _1.learner.name }.uniq
    end

    def overlap?(a, b)
      a.starts_at < b.ends_at && b.starts_at < a.ends_at
    end
  end
end
