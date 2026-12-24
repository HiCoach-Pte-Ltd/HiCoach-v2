module GroupClasses
  # A full class has places open: they go to its waiting list (spec, "The waiting list: two choices",
  # Joshua, 11 Dec 2026).
  #
  # First to those who picked "Join automatically", first in line first, one at a time until no place
  # is open or none of them is left. They are in the class at once, pay by the usual rules, and are
  # told (class_place_given), as the coach is (class_joined). Automatic joining stops 3 hours before
  # the class (WaitingList::AUTOMATIC_UNTIL).
  #
  # Then, when a place is still open, everyone who picked "Tell me when there's a place" is told
  # (class_place_open), once for that place, and after automatic joining has stopped everyone in line
  # is. Telling holds and charges nothing: the place isn't kept for anyone, and the first to join the
  # class has it (Join), someone who was never in line included.
  #
  # For a class within 6 days the card is held before the place is theirs, outside the coach's lock
  # because Airwallex can take seconds; the place is "giving" meanwhile and takes up no space. If the
  # card is declined, there is no card, or the person owes for something they had, they are off the
  # list, told (class_place_missed), and the next in line gets the place. When the bank wants to
  # approve the payment they have the place, and until the usual deadline to approve it
  # (ClassPaymentsJob); past that deadline it goes to the next in line. A later class is held by
  # ClassPaymentsJob as usual, and a card declined then opens the place for the next in line.
  #
  # Someone whose account is switched off is off the list, as when it was switched off
  # (SwitchedOff::Close), and the next in line gets the place. They are told nothing, and their card
  # isn't tried.
  #
  # While HiCoach is closed for a short while (Paused) nothing is given, held or told: the job takes it up once it is open.
  #
  # Someone given a place can give it up free for FREE_FOR, however close the class is, counted from when the
  # notice about it first reaches them, on a phone or by email (notice_reached), or they open it or the class's
  # page. Until then it is free. For someone who can be reached by neither it counts from now.
  class GivePlaces
    FREE_FOR = 1.hour
    # Another run is holding a card for a place that has been "giving" for less than this.
    BUSY_FOR = 2.minutes

    # A run that died half way leaves its places "giving": they are given up, and ClassPaymentsJob
    # lets go of what was held for them.
    def self.clear_stale(now:)
      GroupClassPlace.giving.where(updated_at: ..(now - 15.minutes)).update_all(status: "cancelled", updated_at: now)
    end

    # A push reached a phone (Push.record), the email went out (ReminderMailer), or they opened the notice
    # (NoticeList.read): the hour starts with the first. A fault here is reported and stops none of them.
    def self.notice_reached(notification, now: Time.current)
      return unless notification.kind == "class_place_given"

      start_hour(GroupClassPlace.where(id: notification.data["place_id"]), now)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { free_hour_not_started: "Notification #{notification.id}" })
    end

    # They opened the class's page, which says the place is theirs.
    def self.page_opened(group_class, user, now: Time.current) = start_hour(group_class.places.where(payer: user), now)

    def self.start_hour(places, now)
      places.where(free_from_notice: true).update_all(free_from_notice: false, free_until: now + FREE_FOR, updated_at: now)
    end
    private_class_method :start_hour

    def initialize(group_class, now:)
      @class = group_class
      @coach = group_class.coach_profile
      @now = now
    end

    # How many times a place was given.
    def call
      return 0 if Paused.on?

      given = 0
      while (step = CoachLock.with(@coach) { start })
        given += 1 if step == :given || (step.is_a?(GroupClassWait) && hold(step))
      end
      CoachLock.with(@coach) { tell }
      given
    rescue Payments::Unavailable => e
      # The same person is tried again on the next run, and nobody is told before then.
      KeepsFailures.not_done("GroupClass #{@class.id}", e)
      given
    end

    private

    # Inside the coach's lock: :given or :missed when that is settled already, the place in line
    # when a card must be held first, nil when there is nothing to give.
    def start
      wait = (WaitingList.next_for(@class) if open_place? && WaitingList.gives?(@class, @now) && !busy?)
      return unless wait
      return pass_over(wait) if off?(wait)
      return miss(wait, "no_card") if Payments.on? && !wait.payer.usable_card(@now.in_time_zone.to_date)
      return miss(wait, "owed") if Payments.on? && UnpaidCharge.owing_by?(wait.payer)
      return give(wait) unless Payments::ClassHold.due?(@class, @now)

      @class.place_for(wait.learner, wait.payer).update!(payer: wait.payer, status: "giving", updated_at: @now)
      wait
    end

    # Whether the class, read again, is still to come with a place nobody has.
    def open_place? = @class.reload.to_come?(@now) && @class.joined < @class.capacity && time_free?

    def busy? = GroupClassPlace.giving.where(group_class: @class, updated_at: (@now - BUSY_FOR)..).exists?

    def off?(wait) = [ wait.payer, wait.learner.user ].compact.uniq.any? { Identity::Access.refused?(_1) }

    # A one-off class everybody has left doesn't hold the coach's time, so it may have gone.
    def time_free?
      return true if @class.weekly? || @class.joined.positive?

      Requests::TimeCheck.refuse_unless_free!(@coach, @class.starts_at, @class.ends_at, except_class: @class)
      true
    rescue Requests::Refused
      false
    end

    # Outside the lock: holds the card, then gives the place if it is still there. True when it was
    # given.
    def hold(wait)
      places = GroupClassPlace.giving.where(group_class: @class, learner: wait.learner).includes(:payer, :group_class).to_a
      reason = places.filter_map { why_not(_1) }.first
      given = CoachLock.with(@coach) do
        if reason then miss(wait, reason) && false
        elsif still_there?(wait) then give(wait).present?
        end
      end
      let_go(places) unless given
      given
    rescue Payments::Unavailable
      let_go(places)
      raise
    end

    # nil once the card is held, or when the bank can still be asked; else why not.
    def why_not(place)
      payment = Payments::ClassHold.new(place, now: @now).call
      return "no_card" if payment.nil?
      return if payment.held?
      return "declined" unless payment.status == "needs_action"

      "approval" unless @now < Payments::ClassHold.deadline(place.group_class)
    end

    def still_there?(wait)
      wait.reload.status == "waiting" && wait.automatic? && @class.reload.joined < @class.capacity && WaitingList.gives?(@class, @now)
    end

    # Not given after all: the places are nobody's again, and the money held for them is let go. A
    # place they cancelled late and still pay for keeps its hold.
    def let_go(places)
      places.each do |place|
        GroupClassPlace.giving.where(id: place.id).update_all(status: "cancelled", updated_at: @now)
        next if place.reload.status != "cancelled" || place.late?

        place.card_payments.open.find_each { Payments::ReleaseHold.new(_1, now: @now).call }
      rescue Payments::Unavailable
        # ClassPaymentsJob lets it go.
        nil
      end
    end

    def give(wait)
      free_until = @now + FREE_FOR
      TakePlaces.call([ wait.learner ], payer: wait.payer, classes: [ @class ], now: @now, free_until: free_until)
      place = @class.places.confirmed.find_by(learner: wait.learner)
      place&.update!(free_from_notice: true)
      data = about(wait).merge(place_id: place&.id, free_until: free_until.in_time_zone.iso8601)
      data[:amount_cents] = Price.most_for(@class, wait.learner_id) if Payments.on?
      Notify.record(user: wait.payer, kind: "class_place_given", data: data)
      Notify.record(user: @coach.user, kind: "class_joined",
                    data: about(wait).except(:learner_name, :coach_name, :wait_id)
                                     .merge(learner_names: [ wait.learner.name ], payer_name: wait.payer.name, waiting_list: true,
                                            joined: @class.joined, capacity: @class.capacity))
      OtherParents.tell_of_class("booked", @class, [ OtherParents.place(@class, learner: wait.learner, payer: wait.payer) ])
      :given
    end

    # Inside the coach's lock, with nobody left to give an open place to: whoever in line could take
    # it and hasn't been told of it is told, each payer once. Nothing is held and the place is kept
    # for nobody.
    def tell
      line = WaitingList.line(@class)
      return unless open_place? && !(WaitingList.gives?(@class, @now) && (busy? || WaitingList.next_for(@class, line)))

      off, waits = WaitingList.takers(@class, line).select { _1.told_at.nil? }.partition { off?(_1) }
      GroupClassWait.where(id: off).finish!("left", now: @now)
      GroupClassWait.where(id: waits).update_all(told_at: @now, updated_at: @now)
      waits.group_by(&:payer).each do |payer, mine|
        Notify.record(user: payer, kind: "class_place_open", data: about(mine.first).except(:learner_name))
      end
    end

    # Off the list with nothing said: their account is switched off. The next in line is tried.
    def pass_over(wait)
      GroupClassWait.where(id: wait.id).finish!("left", now: @now)
      :missed
    end

    # Off the list, and told why; the next in line is tried.
    def miss(wait, reason)
      GroupClassWait.where(id: wait.id).finish!("missed", now: @now)
      Notify.record(user: wait.payer, kind: "class_place_missed", data: about(wait).merge(reason: reason))
      :missed
    end

    def about(wait)
      { group_class_id: @class.id, title: @class.shown_title, starts_at: @class.starts_at.in_time_zone.iso8601,
        learner_name: wait.learner.name, coach_name: @coach.user.name, every_week: false, wait_id: wait.id }
    end
  end
end
