module Student
  module App
    # The app's Lessons tab, "History": hicoach.app's lesson history (History) as JSON, with what each lesson or
    # class cost in a few words at the right. id opens a lesson's screen, class_id a class's; with neither the row opens
    # nothing, as on the website.
    class PastLessons
      def initialize(user, now:, page: 1)
        @history = History.new(user, now: now, page: page)
      end

      def call
        { months: @history.months.map { |month| { name: month.name, lessons: month.items.map { row(_1) } } },
          next_page: @history.older_page }
      end

      private

      def row(item) = { id: item.id, class_id: item.class_id, when: item.when_line, title: item.title, who: item.who, cost: item.cost }
    end
  end
end
