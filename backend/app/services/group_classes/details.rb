module GroupClasses
  # A group class as the coach sees it: what was set, how many have joined, what each student pays
  # by class size, and how to share it. Times are ISO 8601 Singapore time.
  module Details
    # When a class too small to run is cancelled: this time on the day before it (Recommended in the
    # spec; the check itself is a later piece).
    MINIMUM_CHECK = "8 pm".freeze

    def self.call(group_class)
      joined = group_class.joined
      { id: group_class.id, title: group_class.shown_title, sport_name: group_class.sport.name,
        starts_at: group_class.starts_at.in_time_zone.iso8601, ends_at: group_class.ends_at.in_time_zone.iso8601,
        location_name: group_class.location_name, description: group_class.description,
        prerequisite: group_class.prerequisite, status: group_class.status,
        capacity: group_class.capacity, min_students: group_class.min_students, joined: joined,
        joined_line: "#{joined} of #{group_class.capacity} joined", lines: lines(group_class, joined),
        rates: group_class.rate_card.rows(from: group_class.min_students, up_to: group_class.capacity,
                                          minutes: group_class.duration_minutes),
        link: Share.call(group_class) }
    end

    # What the coach should know while the class fills:
    #   "Other students can still book this time until the first student joins."
    #   "Needs at least 3 students. If fewer have joined by 8 pm the night before, the class is
    #   cancelled and nobody is charged."
    def self.lines(group_class, joined)
      minimum = group_class.min_students
      [ ("Other students can still book this time until the first student joins." if joined.zero?),
        ("Needs at least #{minimum} students. If fewer have joined by #{MINIMUM_CHECK} the night before, " \
         "the class is cancelled and nobody is charged." if minimum > 1) ].compact
    end
    private_class_method :lines
  end
end
