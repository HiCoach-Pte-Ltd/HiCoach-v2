module GroupClasses
  # A group class as the coach sees it: what was set, how many have joined, what each student pays
  # by class size, and how to share it. Times are ISO 8601 Singapore time. A week of a weekly class
  # has repeats_line ("Every Wednesday", or "Every Wednesday until Wed 31 Mar 2027"; null for a
  # one-off class), counts the students in that week, and shares the weekly class's one link.
  #   students        who is in it, in the order they joined: learner_name, and payer_name when a
  #                   parent pays
  #   can_cancel      whether the coach can still cancel it: open and not started
  #   cancel_choices  what Cancel asks, each {scope, label}: "this_class", and for a weekly class
  #                   "all_later" too; empty when it can't be cancelled
  #   cancel_line     under the choices: who is told and that nobody is charged
  #   cancelled_line  why a cancelled class isn't happening, else null
  module Details
    # When a class too small to run is cancelled: this time on the day before it (Recommended in the
    # spec; the check itself is a later piece).
    MINIMUM_CHECK = "8 pm".freeze

    def self.call(group_class, now: Time.current)
      places = group_class.places.confirmed.includes(:learner, :payer).order(:created_at, :id).to_a
      joined = places.size
      { id: group_class.id, title: group_class.shown_title, sport_name: group_class.sport.name,
        starts_at: group_class.starts_at.in_time_zone.iso8601, ends_at: group_class.ends_at.in_time_zone.iso8601,
        location_name: group_class.location_name, description: group_class.description,
        prerequisite: group_class.prerequisite, status: group_class.status,
        repeats_line: group_class.group_class_series&.repeats_line,
        capacity: group_class.capacity, min_students: group_class.min_students, joined: joined,
        joined_line: group_class.joined_line(joined), lines: lines(group_class, joined),
        rates: group_class.rate_card.rows(from: group_class.min_students, up_to: group_class.capacity,
                                          minutes: group_class.duration_minutes),
        students: places.map { { learner_name: _1.learner.name, payer_name: (_1.payer.name if _1.learner.user_id != _1.payer_id) } },
        can_cancel: group_class.to_come?(now), cancel_choices: cancel_choices(group_class, now),
        cancel_line: cancel_line(joined), cancelled_line: cancelled_line(group_class),
        link: Share.call(group_class) }
    end

    def self.cancel_choices(group_class, now)
      return [] unless group_class.to_come?(now)
      return [ { scope: "this_class", label: "Cancel this class" } ] unless group_class.weekly?

      [ { scope: "this_class", label: "Just this class (#{Copy.day(group_class.starts_at)})" },
        { scope: "all_later", label: "This and all later classes" } ]
    end

    # "Its 3 students are told, and nobody is charged.", or "Nobody has joined yet, so nobody is told."
    def self.cancel_line(joined)
      return "Nobody has joined yet, so nobody is told." if joined.zero?

      "#{joined == 1 ? 'Its student is' : "Its #{joined} students are"} told, and nobody is charged."
    end

    def self.cancelled_line(group_class)
      return unless group_class.status == "cancelled"

      case group_class.cancelled_reason
      when "holiday" then "Cancelled for your holiday. The students were told, and nobody was charged."
      when "too_few"
        "Cancelled: fewer than #{group_class.min_students == 1 ? '1 student' : "#{group_class.min_students} students"} had joined " \
          "by #{MINIMUM_CHECK} the night before. Nobody was charged."
      else "You cancelled this class. The students were told, and nobody was charged."
      end
    end

    # What the coach should know while the class fills:
    #   "Other students can still book this time until the first student joins."
    #   "Needs at least 3 students. If fewer have joined by 8 pm the night before, the class is
    #   cancelled and nobody is charged."
    # For a weekly class:
    #   "This time is held for the class every week, so nobody else can book it."
    #   "Needs at least 3 students each week. A week with fewer by 8 pm the night before is
    #   cancelled, and nobody is charged for it."
    def self.lines(group_class, joined)
      minimum = group_class.min_students
      return weekly_lines(minimum) if group_class.weekly?

      [ ("Other students can still book this time until the first student joins." if joined.zero?),
        ("Needs at least #{minimum} students. If fewer have joined by #{MINIMUM_CHECK} the night before, " \
         "the class is cancelled and nobody is charged." if minimum > 1) ].compact
    end

    def self.weekly_lines(minimum)
      [ "This time is held for the class every week, so nobody else can book it.",
        ("Needs at least #{minimum} students each week. A week with fewer by #{MINIMUM_CHECK} the night before is " \
         "cancelled, and nobody is charged for it." if minimum > 1) ].compact
    end
    private_class_method :lines, :weekly_lines, :cancel_choices, :cancel_line, :cancelled_line
  end
end
