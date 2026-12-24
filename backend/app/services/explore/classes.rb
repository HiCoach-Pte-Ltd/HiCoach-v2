module Explore
  # "Group classes" in Find a coach (slice 11, piece 9; spec, "Find a coach, 14 Dec 2026"): the classes open to
  # "Anyone" of the coaches Find a coach lists (Listed), for the sport picked, as on each coach's booking page
  # (GroupClasses::Listed: a class hidden from this login is left out, a full one says so, and someone with a
  # place reads "Your place is booked"). The tags don't narrow them: they are about the coach, not the class.
  #
  # The order: with an area, the nearest first, a straight line from the area's centre to the class's own place
  # (a place that was only typed, or whose position Google's 30 days cleared, comes after those with one), then
  # the soonest. Without an area, the soonest first.
  module Classes
    # item: the class's GroupClasses::Listed::Item; coach_line: "With Daniel Reyes"; distance_line: "About 4 km from
    # Tampines", or nil without an area or a position.
    Row = Data.define(:item, :coach_line, :distance_line)

    # shortcut: every class shows, with no "Show more"; page them as Search pages the coaches once Find a
    # coach lists more than about 50 classes.
    # coaches: Listed.coaches, for a screen that has read them.
    def self.call(user, sport: nil, area: nil, now: Time.current, coaches: Listed.coaches(now: now))
      area = Areas.find(area)
      ids = with_classes(now)
      rows = GroupClasses::Listed.classes(coaches.select { ids.include?(_1.id) }, user, now: now)
                                 .select { sport.blank? || Sports.key(_1.sport) == sport.to_s }
                                 .map { [ _1, kilometres(_1, area, now) ] }
                                 .sort_by { |group_class, km| [ km ? 0 : 1, km || 0, group_class.starts_at ] }
      items = GroupClasses::Listed.items(rows.map(&:first), user, now: now)
      rows.zip(items).map do |(group_class, km), item|
        Row.new(item: item, coach_line: "With #{group_class.coach_profile.user.name}", distance_line: km && Areas.distance_line(km.round, area))
      end
    end

    # The coaches with a class to come open to "Anyone", one query, so the coaches without one cost nothing.
    # Search finds them by the "Group lessons" tag too.
    def self.with_classes(now)
      to_come = GroupClass.where(status: "open").where("starts_at > ?", now)
      to_come.where(listed: true).or(to_come.where(group_class_series_id: GroupClassSeries.where(listed: true).select(:id)))
             .distinct.pluck(:coach_profile_id).to_set
    end

    def self.kilometres(group_class, area, now)
      place = group_class.place
      Areas.km(area, place.latitude, place.longitude) if area && place&.position?(now)
    end
    private_class_method :kilometres
  end
end
