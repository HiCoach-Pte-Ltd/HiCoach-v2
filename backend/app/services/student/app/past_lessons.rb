module Student
  module App
    # The app's Lessons tab, "History": the same lessons and classes as hicoach.app's lesson history (History),
    # each with what it cost in a few words at the right.
    class PastLessons
      def initialize(user, now:, page: 1)
        @user = user
        @now = now
        @history = History.new(user, now: now, page: page)
      end

      def call
        months = @history.records.group_by { |starts_at, _| month(starts_at) }
        { months: months.map { |name, rows| { name: name, lessons: rows.map { |_, record| row(record) } } },
          next_page: @history.older_page }
      end

      private

      # "December", or "December 2025" in another year than this one.
      def month(starts_at)
        local = starts_at.in_time_zone
        local.strftime(local.year == @now.in_time_zone.year ? "%B" : "%B %Y")
      end

      # A class opens nothing, as on the website, so it has no id.
      def row(record)
        lesson = record.is_a?(Lesson)
        event = lesson ? record : record.group_class
        { id: (record.id if lesson), when: Copy.day_time(event.starts_at),
          title: lesson ? Words.lesson(record) : Words.group_class(event), who: Words.who(record.learner, @user),
          cost: PaymentLine.new(record, @user).short }
      end
    end
  end
end
