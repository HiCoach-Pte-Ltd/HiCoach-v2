module GroupClasses
  # The waiting list of a full class (spec, "The waiting list", Joshua, 11 Dec 2026, and "The waiting
  # list: two choices"). Each learner has a place in line of their own, and picks a way
  # (GroupClassWait#way). When a place opens, the first in line who joins automatically gets it and
  # pays by the usual rules, without being asked again (GivePlaces). When nobody joining automatically
  # can have it, those who asked to be told are told (tell_open), and whoever joins first has it.
  # A weekly class has one list, automatic only: it gives one week's place when someone gives up one
  # week, and a place every week when someone leaves.
  module WaitingList
    # Places are given automatically until this long before the class starts, and a one-off class's
    # list can be joined until then. After that everyone on the list is told when a place opens, and
    # whoever joins first has it.
    CLOSES_BEFORE = 3.hours

    def self.waits(group_class) = GroupClassWait.waiting.for_class(group_class)

    # What "Leave the waiting list" tells the student, on hicoach.app and in the app.
    LEFT_NOTICE = "The place in line is given up.".freeze
    # What switching the way to wait tells the student.
    SWITCHED_NOTICES = { "automatic" => "Changed to joining automatically when a place opens.",
                         "tell" => "Changed to being told when a place opens." }.freeze

    # Takes one of this login's learners (Family) off the class's list. Whether they were in line.
    def self.leave(group_class, user, learner_id, now:)
      CoachLock.with(group_class.coach_profile) do
        waits(group_class).where(id: Family.waits(user).select(:id)).where(learner_id: learner_id.to_s).finish!("left", now: now)
      end.positive?
    end

    # Whether that learner of this login's family left the class's list already: after leave found them not in
    # line, it was sent twice.
    def self.left?(group_class, user, learner_id)
      GroupClassWait.for_class(group_class).exists?(id: Family.waits(user).select(:id), learner_id: learner_id.to_s, status: "left")
    end

    # Whether a place in this class can still be given to someone in line.
    def self.gives?(group_class, now) = group_class.status == "open" && now <= group_class.starts_at - CLOSES_BEFORE

    # Whether the list can be joined. A weekly class's list goes on to its later weeks.
    def self.open?(group_class, now) = group_class.weekly? ? group_class.to_come?(now) : gives?(group_class, now)

    # Whether the two ways are offered: not for a weekly class, whose list is automatic only.
    def self.ways?(group_class) = !group_class.weekly?

    # Everyone in line who can be given a place automatically, first in line first: not someone HiCoach
    # has stopped from booking.
    def self.line(group_class)
      waits(group_class).automatic.includes(:learner, :payer).in_line.reject { BookingStop.stopped?(_1.payer) }
    end

    # Switches one of this login's learners in line to the other way (way: "automatic" or "tell"),
    # keeping their place in line. Joining automatically needs a card that can be used while payments
    # are on. Whether they were in line. Raises Requests::Refused (class_wait_way, card_needed).
    def self.switch(group_class, user, learner_id, way, now:)
      raise Requests::Refused.new("class_wait_way", Copy.refusal("class_wait_way")) unless GroupClassWait::WAYS.include?(way) && ways?(group_class)
      if way == "automatic" && Payments.on? && !user.usable_card(now.in_time_zone.to_date)
        raise Requests::Refused.new("card_needed", Copy.refusal("class_card_needed"))
      end

      CoachLock.with(group_class.coach_profile) do
        waits(group_class).where(id: Family.waits(user).select(:id)).where(learner_id: learner_id.to_s)
                          .update_all(way: way, updated_at: now).positive?
      end
    end

    # A place is open in a one-off class and nobody joining automatically is to have it: tells those in
    # line who asked to be told, and from CLOSES_BEFORE everyone in line, one notice per payer
    # (class_place_open). Each is told once for each place given up: not again until another is.
    # Called by GivePlaces once it has given what it can. How many were told.
    def self.tell_open(group_class, now:)
      return 0 unless ways?(group_class) && group_class.status == "open" && group_class.starts_at > now && spaces(group_class).positive?
      return 0 if gives?(group_class, now) && next_for(group_class)

      # shortcut: "a place was given up since they were told" is read from the latest change to a given-up
      # place, so another change to one (its late charge settled) can tell them again. Upgrade to a record
      # of each opening if people say they are told twice.
      opened = group_class.places.where(status: "cancelled").maximum(:updated_at)
      in_class = group_class.places.confirmed.pluck(:learner_id)
      waits = waits(group_class).includes(:learner, :payer).in_line
      waits = waits.where(way: "tell") if gives?(group_class, now)
      waits = waits.where(told_at: nil).or(waits.where(told_at: ...opened)) if opened
      waits = waits.reject { in_class.include?(_1.learner_id) || [ _1.payer, _1.learner.user ].compact.uniq.any? { |user| Identity::Access.refused?(user) } }
      return 0 if waits.empty?

      GroupClassWait.where(id: waits.map(&:id)).update_all(told_at: now, updated_at: now)
      waits.group_by(&:payer).each do |payer, mine|
        Notify.record(user: payer, kind: "class_place_open",
                      data: { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
                              learner_names: mine.map { _1.learner.name }, wait_id: mine.first.id })
      end
      waits.size
    end

    # Who is next for a place in this one class, or nil. Passed over: someone in it already, someone
    # away that day, and someone who gave up this very class since they joined the list.
    def self.next_for(group_class, line = line(group_class))
      return if line.empty?

      ids = line.map(&:learner_id)
      away = StudentHolidays.away_ids(ids, group_class.coach_profile, group_class.starts_at.in_time_zone.to_date)
      places = group_class.places.where(learner_id: ids).index_by(&:learner_id)
      line.find { |wait| !away.include?(wait.learner_id) && wants?(places[wait.learner_id], wait) }
    end

    # Whether someone in line goes before a student who joins now. one_week: the student is in the
    # weekly class already and only wants this week back.
    def self.ahead?(group_class, now, one_week: false)
      return open?(group_class, now) && line(group_class).any? if group_class.weekly? && !one_week

      gives?(group_class, now) && next_for(group_class).present?
    end

    # The places left in this class; for a weekly class, in this week.
    def self.spaces(group_class) = group_class.capacity - group_class.joined

    # The places left in a weekly class for someone who comes every week.
    def self.spaces_every_week(series) = series.capacity - series.members.confirmed.count

    # The class isn't happening any more: its list ends, and each payer in line is told once
    # (class_wait_ended). every_week: the whole weekly class is cancelled. One week of it being
    # cancelled leaves the list as it is.
    def self.close(classes, reason:, every_week:, now:)
      classes = classes.reject(&:weekly?) unless every_week
      classes.uniq { _1.group_class_series_id || _1.id }.each do |group_class|
        waiting = waits(group_class).includes(:learner, :payer).in_line.to_a
        waits(group_class).finish!("closed", now: now)
        waiting.group_by(&:payer).each do |payer, mine|
          Notify.record(user: payer, kind: "class_wait_ended",
                        data: { group_class_id: group_class.id, title: group_class.shown_title, reason: reason,
                                starts_at: group_class.starts_at.in_time_zone.iso8601, every_week: every_week,
                                learner_names: mine.map { _1.learner.name } })
        end
      end
    end

    # A place in a class, or in a weekly class, has opened: the places are given in the background,
    # because holding a card can take seconds. Nothing is asked when nobody is in line.
    def self.place_opened(group_class)
      GiveClassPlacesJob.perform_later(group_class.id) if waits(group_class).exists?
    end

    # Whether someone in line would take a place in a class: not when they have it, or gave up this
    # very class since they joined the list. place: theirs in that class, or nil.
    def self.wants?(place, wait)
      case place&.status
      when nil, "giving" then true
      when "cancelled" then place.cancelled_at.nil? || place.cancelled_at <= wait.created_at
      else false
      end
    end
  end
end
