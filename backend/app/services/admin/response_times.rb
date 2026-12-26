module Admin
  # How long people take to answer, for the admin panel's Response times page (Joshua, 9 Dec 2026),
  # over the last DAYS days, for all coaches and for each one, counted by ResponseClock:
  #
  #   bookings       a student asks for a lesson (or a weekly lesson, counted once): until the coach
  #                  accepts or declines it; expired: nobody answered in time
  #   links          a coach sends a lesson link: until the student confirms or declines it; expired:
  #                  nobody did
  #   moves          someone asks to move a lesson: until the other side accepts or declines; expired:
  #                  it lapsed
  #   cancellations  a lesson or class is cancelled: until someone other than the one who cancelled
  #                  first opens it; unseen: nobody has yet
  #
  # Each figure: how many, the typical time (the middle one) and the slowest 1 in 10. Built from
  # LessonEvent, which starts on 9 Dec 2026, and from move requests.
  class ResponseTimes
    DAYS = 30
    Figure = Data.define(:count, :answered, :typical, :slowest, :missed) do
      def missed_share = count.zero? ? 0 : (missed * 100.0 / count).round
    end
    MEASURES = %i[bookings links moves cancellations].freeze

    # How one coach answered the bookings asked for in the range, up to now: the coach's own Stats
    # (Coach::StatsPage) count as this page does.
    def self.bookings_of(coach_profile, range:, now:)
      new(now: [ range.end, now ].min, from: range.begin, coach: coach_profile).bookings_figure
    end

    # from, coach: another start than DAYS days ago, and one coach's bookings only (bookings_of).
    def initialize(now:, from: now - DAYS.days, coach: nil)
      @now = now
      @from = from
      @coach = coach
    end

    def bookings_figure = figure(bookings)

    # { measure => Figure } for everyone.
    def overall = MEASURES.index_with { figure(samples(_1)) }

    # [[the coach (User), { measure => Figure }]], busiest coach first.
    def by_coach
      grouped = MEASURES.index_with { samples(_1).group_by(&:first) }
      ids = grouped.values.flat_map(&:keys).uniq
      coaches = CoachProfile.where(id: ids).includes(user: :coach_profile).to_h { [ _1.id, _1.user ] }
      rows = ids.map { |id| [ coaches[id], MEASURES.index_with { figure(grouped[_1][id] || []) } ] }
      rows.sort_by { |coach, figures| [ -figures.values.sum(&:count), coach.name.to_s ] }
    end

    private

    # [[coach_profile_id, seconds or nil (no answer yet), missed?]]
    def samples(measure)
      @samples ||= {}
      @samples[measure] ||= send(measure)
    end

    def bookings = waiting_lessons("waiting_for_coach", answers: %w[accepted declined])

    def links = waiting_lessons("waiting_for_student", answers: %w[accepted declined])

    # Lessons made waiting in the window, one per weekly series: from made to the first answer.
    def waiting_lessons(status, answers:)
      made = LessonEvent.where(kind: "made", at: @from..@now).where("data->>'status' = ?", status)
                        .joins(:lesson)
      made = made.where(lessons: { coach_profile_id: @coach.id }) if @coach
      # Only these columns: a coach's "All time" is thousands of lessons.
      made = made.pluck(:lesson_id, :at, "lessons.coach_profile_id", "lessons.recurring_series_id").uniq { |lesson_id, _, _, series_id| series_id || lesson_id }
      first = LessonEvent.where(lesson_id: made.map(&:first), kind: answers + %w[expired]).in_order.pluck(:lesson_id, :kind, :at)
                         .each_with_object({}) { |(lesson_id, *answer), found| found[lesson_id] ||= answer }
      made.map do |lesson_id, asked_at, coach_id, _|
        kind, answered_at = first[lesson_id]
        missed = kind == "expired"
        [ coach_id, (ResponseClock.seconds(asked_at, answered_at) if kind && !missed), missed ]
      end
    end

    def moves
      RescheduleRequest.joins(:lesson).where(created_at: @from..@now).select("reschedule_requests.*, lessons.coach_profile_id").map do |request|
        answered = request.answered_at && request.status.in?(%w[accepted declined])
        [ request.coach_profile_id, (ResponseClock.seconds(request.created_at, request.answered_at) if answered), request.status == "lapsed" ]
      end
    end

    def cancellations
      ended = LessonEvent.where(kind: "cancelled", at: @from..@now).includes(:lesson, :group_class).to_a
      seen = LessonEvent.where(kind: "seen").where("lesson_id IN (:ids) OR group_class_id IN (:ids)",
                                                   ids: ended.flat_map { [ _1.lesson_id, _1.group_class_id ] }.compact.presence || [ nil ])
                        .in_order.group_by { _1.lesson_id || _1.group_class_id }
      ended.map do |event|
        first = seen[event.lesson_id || event.group_class_id]&.find { _1.at >= event.at }
        coach = (event.lesson || event.group_class).coach_profile_id
        [ coach, (ResponseClock.seconds(event.at, first.at) if first), false ]
      end
    end

    def figure(rows)
      times = rows.filter_map { _1[1] }.sort
      Figure.new(count: rows.size, answered: times.size, typical: middle(times), slowest: slowest(times), missed: rows.count { _1[2] })
    end

    def middle(times) = times.empty? ? nil : times[(times.size - 1) / 2]

    # The slowest 1 in 10: the time 9 in 10 answers were quicker than or as quick as.
    def slowest(times) = times.empty? ? nil : times[((times.size - 1) * 0.9).ceil]
  end
end
