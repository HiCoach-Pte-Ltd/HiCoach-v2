module GroupClasses
  # A group class at a glance, for the coach's Schedule and Home (spec, "Classes in Schedule and
  # Home", 8 Dec 2026): its name, time, place and how many have joined. Times are ISO 8601
  # Singapore time. joined is 0 while nobody is in it. weekly is true for a week of a weekly class,
  # which holds the coach's time whoever has joined. rain is what the card says about rain
  # (Rain::Cards), as on a lesson card but with no message to send, or nil.
  # ended is how a class that is over ended, as a lesson card's status says it: "completed", or
  # "stopped_by_weather", which it is from the moment weather stopped it, as a lesson is, "missed_by_coach" from the
  # moment the coach's no-show is settled, or "cancelled"; nil until then. "waiting_for_answer" is a class that has ended
  # while a report that the coach didn't show up waits for the coach: it decides whether anybody pays.
  module Card
    def self.call(group_class, joined, now:, rain: nil)
      { id: group_class.id, title: group_class.shown_title,
        starts_at: group_class.starts_at.in_time_zone.iso8601, ends_at: group_class.ends_at.in_time_zone.iso8601,
        location_name: group_class.location_name, place_line: Places.line(group_class), capacity: group_class.capacity, joined: joined,
        joined_line: group_class.joined_line(joined), weekly: group_class.weekly?,
        ended: ended(group_class, now), rain: rain }
    end

    def self.ended(group_class, now)
      return "cancelled" if group_class.status == "cancelled"
      return "missed_by_coach" if group_class.missed_by_coach?
      return "stopped_by_weather" if group_class.weather_stopped_at

      return if group_class.ends_at > now

      group_class.waiting_no_shows.any?(&:answerable?) ? "waiting_for_answer" : "completed"
    end
    private_class_method :ended

    # Cards for the coach's classes that start from `from` up to (not including) `to`, in start
    # order: open classes still to start, and open classes with a student in (they ran, or are on).
    # A class that started with nobody in it, that lost its time to another booking, or that was
    # cancelled is left out.
    def self.between(coach_profile, from, to, now:)
      classes = coach_profile.group_classes.where(status: "open", starts_at: from...to)
                             .includes(:sport, :accepted_no_shows, :waiting_no_shows).order(:starts_at, :id).to_a
      joined = joined_counts(classes)
      shown = classes.select { joined[_1.id].positive? || _1.starts_at > now }
      rain = Rain::Cards.for(shown, now: now)
      shown.map { call(_1, joined[_1.id], now: now, rain: rain[_1.id]) }
    end

    # How many students are in each class, by class id (0 for a class nobody has joined): one query.
    def self.joined_counts(classes)
      counts = Hash.new(0)
      return counts if classes.empty?

      counts.merge!(GroupClassPlace.confirmed.where(group_class_id: classes.map(&:id)).group(:group_class_id).count)
    end
  end
end
