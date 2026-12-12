module GroupClasses
  # The waiting list of a full class (spec, "The waiting list", Joshua, 11 Dec 2026). When a place
  # opens, the first in line gets it and pays by the usual rules, without being asked again
  # (GivePlaces). Each learner has a place in line of their own. A weekly class has one list: it gives
  # one week's place when someone gives up one week, and a place every week when someone leaves.
  module WaitingList
    # Places are given until this long before the class starts. After that a place that opens goes to
    # whoever joins first.
    CLOSES_BEFORE = 2.hours

    def self.waits(group_class) = GroupClassWait.waiting.for_class(group_class)

    # What "Leave the waiting list" tells the student, on hicoach.app and in the app.
    LEFT_NOTICE = "The place in line is given up.".freeze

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

    # Everyone in line who can be given a place at all, first in line first: not someone HiCoach has
    # stopped from booking.
    def self.line(group_class)
      waits(group_class).includes(:learner, :payer).in_line.reject { BookingStop.stopped?(_1.payer) }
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
