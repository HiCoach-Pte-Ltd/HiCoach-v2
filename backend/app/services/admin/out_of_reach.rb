module Admin
  # What was cancelled in the last 24 hours only because Airwallex couldn't be reached to hold the money: lessons
  # (Payments::HoldFailed) and students' places in group classes (GroupClasses::PlaceLost). Every page of the panel says
  # it in one line, with a link to them. The student and the coach have been told already, and nothing here changes
  # whether a lesson is cancelled. Read only.
  # shortcut: listed all at once, as a day of them is a few hundred at most; page it when a day has thousands.
  class OutOfReach
    SINCE = 24.hours

    def initialize(now:)
      @from = now - SINCE
    end

    # The soonest first, as those people have the least time to book again.
    def lessons
      Lesson.where(status: "cancelled").joins(:cancellation).order(:starts_at, :id)
            .where(cancellations: { detail: Cancellation::OUT_OF_REACH, cancelled_at: @from.. })
    end

    # The classes go on; a student of each lost the place.
    def classes = GroupClass.where(id: places.select(:group_class_id)).order(:starts_at, :id)

    # "6 lessons were cancelled and 1 place in a group class was lost in the last 24 hours because Airwallex couldn't be
    # reached". Nil when there were none.
    def line
      return @line if defined?(@line)

      lost = [ said(lessons.count, "lesson", "cancelled"), said(places.count, "place in a group class", "lost") ].compact
      @line = ("#{lost.join(' and ')} in the last 24 hours because Airwallex couldn't be reached" if lost.any?)
    end

    private

    def places
      GroupClassPlace.where(status: "cancelled", cancelled_reason: Cancellation::OUT_OF_REACH, cancelled_at: @from..)
    end

    def said(count, what, happened)
      "#{count} #{what.sub(/\A\w+/) { _1.pluralize(count) }} #{count == 1 ? 'was' : 'were'} #{happened}" if count.positive?
    end
  end
end
