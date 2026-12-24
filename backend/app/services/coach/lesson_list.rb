module Coach
  # The coach's lesson lists: upcoming, completed and cancelled, a page of 20 at a time. Completed and cancelled hold
  # the coach's group classes too, in one order with the lessons, so a page is 20 of the two together. The classes to
  # come are on Schedule (GroupClasses::Card.between).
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
      # One more than a page, to know whether there is a next page.
      found = ids_in_order
      shown = found.first(PER_PAGE).group_by(&:first).transform_values { |rows| rows.map(&:last) }
      { lessons: lesson_cards(shown.fetch("lesson", [])), group_classes: class_cards(shown.fetch("class", [])),
        next_page: (@page + 1 if found.size > PER_PAGE) }
    end

    private

    # [["lesson", id], ["class", id], ...]
    def ids_in_order
      both = lessons.select("'lesson' AS kind", :id, :starts_at).arel.union(:all, classes.select("'class' AS kind", :id, :starts_at).arel)
      way = @list == "upcoming" ? :asc : :desc
      Lesson.from(Arel::Nodes::TableAlias.new(both, :lessons)).order(starts_at: way, id: way)
            .limit(PER_PAGE + 1).offset((@page - 1) * PER_PAGE).pluck(:kind, :id)
    end

    def lesson_cards(ids)
      found = Lesson.where(id: ids).includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests)
      LessonCard.for_list(found.in_order_of(:id, ids).to_a, now: @now)
    end

    def class_cards(ids)
      found = GroupClass.where(id: ids).includes(:sport, :accepted_no_shows, :waiting_no_shows).in_order_of(:id, ids).to_a
      joined = GroupClasses::Card.joined_counts(found)
      found.map { GroupClasses::Card.call(_1, joined[_1.id], now: @now) }
    end

    def lessons
      all = Lesson.where(coach_profile: @coach)
      case @list
      when "upcoming" then all.where(status: %w[confirmed waiting_for_student]).where("starts_at >= ?", @now)
      when "completed" then all.completed
      else all.cancelled_or_declined
      end
    end

    # Classes a student was in when they ended or were cancelled, and those that ended with nobody left in them when one who
    # cancelled late pays for the place. The weeks of a weekly class nobody joined, and a class
    # the coach took back before anyone did, are left out. A student who cancels a class they started gives up their
    # place with it.
    def classes
      all = @coach.group_classes
      joined = all.where(id: GroupClassPlace.confirmed.select(:group_class_id))
      case @list
      when "upcoming" then all.where("FALSE")
      when "completed" then all.where(id: GroupClassPlace.paid_for.select(:group_class_id), status: "open").where("ends_at <= ?", @now)
      else joined.or(all.where(cancelled_reason: "starter")).where(status: "cancelled")
      end
    end
  end
end
