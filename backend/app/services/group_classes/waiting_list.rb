module GroupClasses
  # The waiting list of a full class (spec, "The waiting list: two choices", Joshua, 11 Dec 2026). Each
  # learner has a place in line of their own, and waits one of two ways (GroupClassWait#way), which the
  # student picks when joining the list and can change at any time (switch):
  #   automatic  "Join automatically". When a place opens, the first of these in line has it at once and
  #              pays by the usual rules, without being asked again (GivePlaces), until STOPS_BEFORE the
  #              class, so nobody is charged for a class they can't get to.
  #   tell_me    "Tell me when there's a place". When a place opens and nobody gets it automatically, all
  #              of these are told at once, and the first to take it has it (GivePlaces#take).
  # Past STOPS_BEFORE everyone in line is told instead. A weekly class has a list for each week: a place
  # in line is for the one class whose page it was joined on.
  module WaitingList
    # Places are given automatically until this long before the class starts.
    STOPS_BEFORE = 3.hours

    def self.waits(group_class) = GroupClassWait.waiting.for_class(group_class)

    # The places in line of this login's learners (Family) in the class's list.
    def self.mine(group_class, user) = waits(group_class).where(id: Family.waits(user).select(:id))

    # What "Leave the waiting list" tells the student, on hicoach.app and in the app.
    LEFT_NOTICE = "The place in line is given up.".freeze

    # Takes one of this login's learners off the class's list. Whether they were in line.
    def self.leave(group_class, user, learner_id, now:)
      CoachLock.with(group_class.coach_profile) do
        mine(group_class, user).where(learner_id: learner_id.to_s).finish!("left", now: now)
      end.positive?
    end

    # Whether that learner of this login's family left the class's list already: after leave found them not in
    # line, it was sent twice.
    def self.left?(group_class, user, learner_id)
      GroupClassWait.for_class(group_class).exists?(id: Family.waits(user).select(:id), learner_id: learner_id.to_s, status: "left")
    end

    # The place in line of one of this login's learners that became their place in the class, while
    # they have it: taking the place or changing the way, sent twice, finds it and answers as the
    # first time did.
    def self.given(group_class, user, learner_id)
      return unless group_class.places.confirmed.exists?(learner_id: learner_id.to_s)

      GroupClassWait.for_class(group_class).includes(:learner, :payer)
                    .where(id: Family.waits(user).select(:id), learner_id: learner_id.to_s, status: "given").order(:updated_at).last
    end

    # One of this login's learners changes how they wait, and keeps their place in line. Joining
    # automatically needs a saved card on the account that pays. Sent twice, the second changes nothing.
    # The place in line as it now is. Refused: class_way, class_not_in_line, card_needed.
    def self.switch(group_class, user, learner_id, way, now:)
      refuse("class_way") unless GroupClassWait::WAYS.include?(way.to_s)

      CoachLock.with(group_class.coach_profile) do
        wait = mine(group_class, user).includes(:learner, :payer).find_by(learner_id: learner_id.to_s)
        next given(group_class, user, learner_id) || refuse("class_not_in_line") unless wait
        refuse("card_needed", "class_auto_card") if way.to_s == "automatic" && !wait.automatic? && !card?(wait.payer, now)

        wait.update!(way: way.to_s)
        wait
      end
    end

    # What the student is told after switching: "Chloe now joins automatically.", "You're now told when
    # there's a place for Chloe.", or that they have the place when it was open and came with the change.
    def self.way_notice(wait, user)
      return taken_notice(wait, user) if wait.status == "given"

      own = wait.learner.user_id == user.id
      name = Copy.first_name(wait.learner.name)
      return "#{own ? 'You now join' : "#{name} now joins"} automatically." if wait.automatic?

      "You're now told when there's a place#{" for #{name}" unless own}."
    end

    # What the student is told after taking a place: "Chloe has the place." The page under it says the
    # coach has been told, as for any place.
    def self.taken_notice(wait, user)
      wait.learner.user_id == user.id ? "You have the place." : "#{Copy.first_name(wait.learner.name)} has the place."
    end

    # Whether the account can be charged for a place it is given without being asked: always while
    # payments are off.
    def self.card?(payer, now) = !Payments.on? || payer.usable_card(now.in_time_zone.to_date).present?

    # Whether a place in this class still goes to someone who joins automatically.
    def self.gives?(group_class, now) = group_class.status == "open" && now <= group_class.starts_at - STOPS_BEFORE

    # Everyone in line who can be given a place at all, first in line first: not someone HiCoach has
    # stopped from booking.
    def self.line(group_class)
      waits(group_class).includes(:learner, :payer).in_line.reject { BookingStop.stopped?(_1.payer) }
    end

    # Those in line a place in this class could go to, first in line first. Passed over: someone in it
    # already, someone away that day, and someone who gave up this very class since they joined the list.
    def self.takers(group_class, line = line(group_class))
      return [] if line.empty?

      ids = line.map(&:learner_id)
      away = StudentHolidays.away_ids(ids, group_class.coach_profile, group_class.starts_at.in_time_zone.to_date)
      places = group_class.places.where(learner_id: ids).index_by(&:learner_id)
      line.select { |wait| !away.include?(wait.learner_id) && wants?(places[wait.learner_id], wait) }
    end

    # Who is next to get a place in this class automatically, or nil.
    def self.next_for(group_class) = takers(group_class).find(&:automatic?)

    # Whether someone in line goes before a student who joins now: someone who gets the place
    # automatically. A place only people who asked to be told wait for goes to whoever takes it first.
    def self.ahead?(group_class, now) = gives?(group_class, now) && next_for(group_class).present?

    # The places left in this class; for a weekly class, in this week.
    def self.spaces(group_class) = group_class.capacity - group_class.joined

    # The places left in a weekly class for someone who comes every week.
    def self.spaces_every_week(series) = series.capacity - series.members.confirmed.count

    # These classes aren't happening any more: the list of each ends, and each payer in line is told
    # once for each class (class_wait_ended). every_week: the whole weekly class is cancelled.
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

    # A place in a class has opened: it is given or said in the background, because holding a card can
    # take seconds. Nothing is asked when nobody is in line.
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

    # sentence: the Copy for it, when it isn't the code's own.
    def self.refuse(code, sentence = code)
      raise Requests::Refused.new(code, Copy.refusal(sentence))
    end
    private_class_method :refuse
  end
end
