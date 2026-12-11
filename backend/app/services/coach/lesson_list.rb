module Coach
  # The coach's lesson lists: upcoming, completed and cancelled, a page of 20 at a time.
  class LessonList
    PER_PAGE = 20
    LISTS = %w[upcoming completed cancelled].freeze

    class InvalidList < StandardError; end

    def initialize(coach_profile, list:, page: 1, now: Time.current)
      raise InvalidList, list.to_s unless LISTS.include?(list.to_s)

      @coach = coach_profile
      @list = list.to_s
      @page = [ page.to_i, 1 ].max
      @now = now
    end

    def call
      # One lesson more than a page, to know whether there is a next page.
      found = scope.includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests)
                   .offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      { lessons: LessonCard.for_list(found.first(PER_PAGE), now: @now), next_page: (@page + 1 if found.size > PER_PAGE) }
    end

    private

    def scope
      lessons = Lesson.where(coach_profile: @coach)
      case @list
      when "upcoming"
        lessons.where(status: %w[confirmed waiting_for_student]).where("starts_at >= ?", @now).order(:starts_at, :id)
      when "completed"
        lessons.completed.order(starts_at: :desc, id: :desc)
      else
        lessons.cancelled_or_declined.order(starts_at: :desc, id: :desc)
      end
    end
  end
end
