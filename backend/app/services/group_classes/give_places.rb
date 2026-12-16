module GroupClasses
  # Gives the places that are open in a class to the first in line who joins automatically (spec, "The
  # waiting list", Joshua, 11 Dec 2026, and "The waiting list: two choices"), one at a time until no
  # place is open or nobody is left. They are in the class at once, pay by the usual rules, and are
  # told (class_place_given), as the coach is (class_joined). A place still open then is told to those
  # who asked to be told (WaitingList.tell_open).
  #
  # A weekly class gives what opens: first a place every week, when someone has left the weekly
  # class, then one week's place in each week that has space. Someone given one week stays in line.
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
  # Someone given a place can give it up free for FREE_FOR, however close the class is.
  class GivePlaces
    FREE_FOR = 1.hour
    # Another run is holding a card for a place that has been "giving" for less than this.
    BUSY_FOR = 2.minutes

    # wait: who gets it; classes: the classes they get a place in, soonest first; every_week.
    Offer = Data.define(:wait, :classes, :every_week)

    # A run that died half way leaves its places "giving": they are given up, and ClassPaymentsJob
    # lets go of what was held for them.
    def self.clear_stale(now:)
      GroupClassPlace.giving.where(updated_at: ..(now - 15.minutes)).update_all(status: "cancelled", updated_at: now)
    end

    def initialize(group_class, now:)
      @class = group_class
      @series = group_class.group_class_series
      @coach = group_class.coach_profile
      @now = now
    end

    # How many times a place was given.
    def call
      given = 0
      while (step = CoachLock.with(@coach) { start })
        given += 1 if step == :given || (step.is_a?(Offer) && hold(step))
      end
      CoachLock.with(@coach) { WaitingList.tell_open(@class.reload, now: @now) if time_free?(@class) }
      given
    rescue Payments::Unavailable
      # The same person is tried again on the next run.
      given
    end

    private

    # Inside the coach's lock: :given or :missed when that is settled already, the Offer when a card
    # must be held first, nil when there is nothing to give.
    def start
      offer = next_offer
      return unless offer
      return pass_over(offer) if [ offer.wait.payer, offer.wait.learner.user ].compact.uniq.any? { Identity::Access.refused?(_1) }
      return miss(offer, "no_card") if Payments.on? && !offer.wait.payer.usable_card(@now.in_time_zone.to_date)
      return miss(offer, "owed") if Payments.on? && UnpaidCharge.owing_by?(offer.wait.payer)

      near = near(offer)
      return give(offer) if near.empty?

      near.each { _1.places.find_or_initialize_by(learner: offer.wait.learner).update!(payer: offer.wait.payer, status: "giving", updated_at: @now) }
      offer
    end

    def next_offer
      classes = classes_with_list
      return if classes.empty? || GroupClassPlace.giving.where(group_class: classes, updated_at: (@now - BUSY_FOR)..).exists?

      line = WaitingList.line(@class)
      every_week_offer(classes, line) || one_class_offer(classes, line)
    end

    # The class, or every week made of a weekly class, that places are still given in.
    def classes_with_list
      classes = @series ? @series.group_classes.where(status: "open").order(:starts_at).to_a : [ @class.reload ]
      classes.select { WaitingList.gives?(_1, @now) }
    end

    def every_week_offer(classes, line)
      return unless @series && line.any? && @series.members.confirmed.count < @series.capacity

      wait = line.first
      Offer.new(wait: wait, every_week: true, classes: classes.select { open_to?(_1, wait) })
    end

    # A week is left out when they have it already or gave it up, it is full, or they are away then.
    def open_to?(group_class, wait)
      day = group_class.starts_at.in_time_zone.to_date
      group_class.joined < group_class.capacity && WaitingList.wants?(group_class.places.find_by(learner_id: wait.learner_id), wait) &&
        StudentHolidays.away_ids([ wait.learner_id ], @coach, day).empty?
    end

    def one_class_offer(classes, line)
      classes.each do |group_class|
        next unless group_class.joined < group_class.capacity && time_free?(group_class)

        wait = WaitingList.next_for(group_class, line)
        return Offer.new(wait: wait, classes: [ group_class ], every_week: false) if wait
      end
      nil
    end

    # A one-off class everybody has left doesn't hold the coach's time, so it may have gone.
    def time_free?(group_class)
      return true if group_class.weekly? || group_class.joined.positive?

      Requests::TimeCheck.refuse_unless_free!(@coach, group_class.starts_at, group_class.ends_at, except_class: group_class)
      true
    rescue Requests::Refused
      false
    end

    # The classes whose money is held now.
    def near(offer) = offer.classes.select { Payments::ClassHold.due?(_1, @now) }

    # Outside the lock: holds the card for each near class, then gives the places if they are still
    # there. True when they were given.
    def hold(offer)
      places = GroupClassPlace.giving.where(group_class: near(offer), learner: offer.wait.learner).includes(:payer, :group_class).to_a
      reason = places.filter_map { why_not(_1) }.first
      given = CoachLock.with(@coach) do
        if reason then miss(offer, reason) && false
        elsif still_there?(offer) then give(offer).present?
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

    def still_there?(offer)
      classes = offer.classes.each(&:reload)
      offer.wait.reload.status == "waiting" && classes.all? { WaitingList.gives?(_1, @now) && _1.joined < _1.capacity } &&
        (!offer.every_week || @series.members.confirmed.count < @series.capacity)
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

    def give(offer)
      wait = offer.wait
      free_until = @now + FREE_FOR
      if offer.classes.any?
        TakePlaces.call([ wait.learner ], payer: wait.payer, classes: offer.classes, now: @now, every_week: offer.every_week, free_until: free_until)
      else
        # They have every week made so far already, or those are full: the weeks made later are theirs.
        @series.members.find_or_initialize_by(learner: wait.learner)
               .update!(payer: wait.payer, status: "confirmed", pays_monthly: false, leaves_on: nil)
        GroupClassWait.where(id: wait.id).finish!("given", now: @now)
      end
      tell_given(offer, free_until)
      :given
    end

    def tell_given(offer, free_until)
      wait = offer.wait
      group_class = offer.classes.first || @class
      place = group_class.places.confirmed.find_by(learner: wait.learner)
      data = about(offer).merge(place_id: place&.id, free_until: free_until.in_time_zone.iso8601)
      data[:amount_cents] = Price.most_cents(group_class) if Payments.on?
      Notify.record(user: wait.payer, kind: "class_place_given", data: data)
      Notify.record(user: @coach.user, kind: "class_joined",
                    data: about(offer).except(:learner_name, :coach_name, :wait_id)
                                      .merge(learner_names: [ wait.learner.name ], payer_name: wait.payer.name, waiting_list: true,
                                             joined: group_class.joined, capacity: group_class.capacity))
    end

    # Off the list with nothing said: their account is switched off. The next in line is tried.
    def pass_over(offer)
      GroupClassWait.where(id: offer.wait.id).finish!("left", now: @now)
      :missed
    end

    # Off the list, and told why; the next in line is tried.
    def miss(offer, reason)
      GroupClassWait.where(id: offer.wait.id).finish!("missed", now: @now)
      Notify.record(user: offer.wait.payer, kind: "class_place_missed", data: about(offer).merge(reason: reason))
      :missed
    end

    def about(offer)
      group_class = offer.classes.first || @class
      { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
        learner_name: offer.wait.learner.name, coach_name: @coach.user.name, every_week: offer.every_week, wait_id: offer.wait.id }
    end
  end
end
