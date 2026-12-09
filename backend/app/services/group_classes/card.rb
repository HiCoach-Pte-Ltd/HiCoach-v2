module GroupClasses
  # A group class at a glance, for the coach's Schedule and Home (spec, "Classes in Schedule and
  # Home", 8 Dec 2026): its name, time, place and how many have joined. Times are ISO 8601
  # Singapore time. joined is 0 while nobody is in it. weekly is true for a week of a weekly class,
  # which holds the coach's time whoever has joined. rain is what the card says about rain
  # (Rain::Cards), as on a lesson card but with no message to send, or nil.
  module Card
    def self.call(group_class, joined, rain: nil)
      { id: group_class.id, title: group_class.shown_title,
        starts_at: group_class.starts_at.in_time_zone.iso8601, ends_at: group_class.ends_at.in_time_zone.iso8601,
        location_name: group_class.location_name, capacity: group_class.capacity, joined: joined,
        joined_line: group_class.joined_line(joined), weekly: group_class.weekly?, rain: rain }
    end

    # Cards for the coach's classes that start from `from` up to (not including) `to`, in start
    # order: open classes still to start, and open classes with a student in (they ran, or are on).
    # A class that started with nobody in it, that lost its time to another booking, or that was
    # cancelled is left out.
    def self.between(coach_profile, from, to, now:)
      classes = coach_profile.group_classes.where(status: "open", starts_at: from...to)
                             .includes(:sport).order(:starts_at, :id).to_a
      joined = joined_counts(classes)
      shown = classes.select { joined[_1.id].positive? || _1.starts_at > now }
      rain = Rain::Cards.for(shown, now: now)
      shown.map { call(_1, joined[_1.id], rain: rain[_1.id]) }
    end

    # How many students are in each class, by class id (0 for a class nobody has joined): one query.
    def self.joined_counts(classes)
      counts = Hash.new(0)
      return counts if classes.empty?

      counts.merge!(GroupClassPlace.confirmed.where(group_class_id: classes.map(&:id)).group(:group_class_id).count)
    end
  end
end
