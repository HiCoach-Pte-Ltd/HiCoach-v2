module GroupClasses
  # The waiting list of a full class (spec, "The waiting list: two choices", Joshua, 11 Dec 2026).
  # Each learner has a place in line of their own, with the way they picked (GroupClassWait#way). When
  # a place opens, the first in line who picked "Join automatically" gets it and pays by the usual
  # rules, without being asked again. With nobody to give it to, everyone who picked "Tell me when
  # there's a place" is told, and the first to join has it (GivePlaces). A weekly class has a list
  # for each week.
  module WaitingList
    # Automatic joining stops this long before the class starts, so nobody is charged for a class they
    # can't get to. After that the list can't be joined, and a place that opens is told to everyone
    # still on it.
    AUTOMATIC_UNTIL = 3.hours

    def self.waits(group_class) = GroupClassWait.waiting.where(group_class: group_class)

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
      GroupClassWait.where(group_class: group_class).exists?(id: Family.waits(user).select(:id), learner_id: learner_id.to_s, status: "left")
    end

    # Whether that learner was given a place from the list: after class_not_in_line for "automatic", it was sent twice.
    def self.given?(group_class, user, learner_id)
      GroupClassWait.where(group_class: group_class).exists?(id: Family.waits(user).select(:id), learner_id: learner_id.to_s, status: "given")
    end

    # What changing the way tells the student, on hicoach.app and in the app.
    # For a child it names them. "automatic" with a place open gives it at once: then the page says it is
    # booked, so nothing is said here (nil), or the payment couldn't be held and they are off the list.
    def self.way_notice(group_class, way, user, learner_id, now:)
      child = Learner.where(id: Family.child_ids(user)).find_by(id: learner_id.to_s)
      name = Family.first_name(child.name, user) if child
      status = GroupClassWait.where(group_class: group_class, learner_id: learner_id.to_s).in_line.last&.status
      return if status == "given"
      return "A place was open, but the payment couldn't be held, so #{name || 'you'} didn't get it. Check your card, then join again." if status == "missed"

      if way == "automatic"
        return "Automatic joining has stopped. We'll tell you when there's a place#{" for #{name}" if name}." unless gives?(group_class, now)

        return name ? "#{name} joins automatically when a place opens and it's their turn." : "You'll join automatically when a place opens and you're first in line."
      end

      "We'll tell you when there's a place#{" for #{name}" if name}. #{name || 'You'} won't join automatically."
    end

    # One of this login's learners (Family) in line changes to the other way, keeping their place in
    # line. Sent again, nothing changes. Raises Requests::Refused: class_way, class_not_in_line, and
    # for "Join automatically", which needs a saved card, payment_owed and card_needed. Whoever picks
    # "Join automatically" pays for the place: a child's other parent then pays with their own card. So with shown, what
    # the page said of the class (Page.shown), it is refused when that has changed since (shown_changed): that parent was
    # told of no other price.
    def self.change_way(group_class, user, learner_id, way:, now:, shown: nil)
      refuse("class_way") unless GroupClassWait::WAYS.include?(way)
      check_card!(user, now) if way == "automatic"

      CoachLock.with(group_class.coach_profile) do
        mine = waits(group_class).where(id: Family.waits(user).select(:id), learner_id: learner_id.to_s)
        refuse("class_not_in_line") unless mine.exists?
        changing = mine.where.not(way: way)
        if shown && way == "automatic" && changing.exists?
          Shown.check!(shown, Page.shown(group_class.reload, now), Copy.refusal("class_way_changed"))
        end
        changing.update_all({ way: way, updated_at: now }.merge(way == "automatic" ? { payer_id: user.id } : {}))
      end
    end

    # "Join automatically" needs a saved card when it is picked, and nothing owed, as joining does.
    def self.check_card!(user, now)
      return unless Payments.on?

      refuse("payment_owed", "class_payment_owed") if UnpaidCharge.owing_by?(user)
      refuse("card_needed", "class_card_needed") unless user.usable_card(now.in_time_zone.to_date)
    end

    # Whether a place in this class can still be given to someone in line, and its list joined.
    def self.gives?(group_class, now) = group_class.status == "open" && now <= group_class.starts_at - AUTOMATIC_UNTIL

    # Everyone in line who can be given or told of a place at all, first in line first: not someone
    # HiCoach has stopped from booking. For one class, or several at once.
    def self.line(classes)
      line = waits(classes).includes(:learner, :payer).in_line.to_a
      stopped = line.any? ? BookingStop.standing.where(user_id: line.map(&:payer_id)).pluck(:user_id) : []
      line.reject { stopped.include?(_1.payer_id) }
    end

    # Those in line a place in this class could go to: not someone in it already, someone away that
    # day, or someone who gave up this very class since they joined the list.
    # shortcut: two queries for each class with a place and someone in line for it, which lasts seconds
    # (GiveClassPlacesJob); read them for a whole list at once if many classes are ever left like that.
    def self.takers(group_class, line = line(group_class))
      return [] if line.empty?

      ids = line.map(&:learner_id)
      away = StudentHolidays.away_ids(ids, group_class.coach_profile, group_class.starts_at.in_time_zone.to_date)
      places = group_class.places.where(learner_id: ids).group_by(&:learner_id)
      line.select { |wait| !away.include?(wait.learner_id) && places.fetch(wait.learner_id, []).all? { |place| wants?(place, wait) } }
    end

    # Who is given the next place in this class, or nil: the first who picked "Join automatically".
    def self.next_for(group_class, line = line(group_class)) = takers(group_class, line.select(&:automatic?)).first

    # Whether someone in line goes before a student who joins now.
    def self.ahead?(group_class, now, line = line(group_class)) = gives?(group_class, now) && next_for(group_class, line).present?

    # Those in line for this week of a weekly class that has no place every week, once the list gives nobody a place
    # any more: a place that is free then is theirs to join, for this week only (Page, Join).
    def self.join_this_week(group_class, now, line = line(group_class))
      series = group_class.group_class_series
      return [] if series.nil? || gives?(group_class, now) || spaces_every_week(series).positive?

      takers(group_class, line)
    end

    # The places left in this class; for a weekly class, in this week.
    def self.spaces(group_class) = group_class.capacity - group_class.joined

    # The places left in a weekly class for someone who comes every week.
    def self.spaces_every_week(series) = series.capacity - series.members.confirmed.count

    # The classes aren't happening any more: the list of each ends, and each payer in line is told
    # once for each (class_wait_ended). every_week: the whole weekly class is cancelled.
    def self.close(classes, reason:, every_week:, now:)
      classes.each do |group_class|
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

    # A place in a class has opened: it is given, or told of, in the background, because holding a
    # card can take seconds. Nothing is asked when nobody is in line.
    def self.place_opened(group_class)
      GiveClassPlacesJob.perform_later(group_class.id) if waits(group_class).exists?
    end

    # Whether someone in line would take a place in a class: not when they have it, or gave up this
    # very class since they joined the list. place: one of theirs in that class.
    def self.wants?(place, wait)
      case place.status
      when "giving" then true
      when "cancelled" then place.cancelled_at.nil? || place.cancelled_at <= wait.created_at
      else false
      end
    end

    def self.refuse(code, sentence = code)
      raise Requests::Refused.new(code, Copy.refusal(sentence))
    end
    private_class_method :refuse
  end
end
