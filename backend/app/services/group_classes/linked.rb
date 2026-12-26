module GroupClasses
  # The class a link's code opens (hicoach.app/g/CODE, and the app's screen for it), or nil: a one-off class, or a
  # weekly class's next class to come. week ("2026-12-30") opens another week of the weekly class instead, when
  # this login's family has a place in it.
  module Linked
    def self.find(code, user, week:, now:)
      group_class = GroupClass.find_by_code(code)
      series = GroupClassSeries.find_by_code(code) || group_class&.group_class_series
      return group_class unless series

      week_of(series, user, week) || series.class_to_show(now)
    end

    # The class a page of this link showed, by the id its form sends back (class_id): a press is about that one only,
    # never the next week. Nil without one of this link's; a one-off class's link has only the one.
    def self.shown(code, class_id)
      group_class = GroupClass.find_by_code(code)
      series = GroupClassSeries.find_by_code(code) || group_class&.group_class_series
      series ? series.group_classes.find_by(id: class_id) : group_class
    end

    def self.week_of(series, user, week)
      return unless user && week.present?

      series.group_classes.where(status: "open", id: Family.places(user).confirmed.select(:group_class_id))
            .find_by(starts_at: series.starts_at_on(Date.iso8601(week.to_s)))
    rescue ArgumentError
      nil
    end
    private_class_method :week_of
  end
end
