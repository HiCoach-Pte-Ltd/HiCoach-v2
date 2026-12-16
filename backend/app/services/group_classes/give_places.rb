module GroupClasses
  # Gives the places that are open in a class to its waiting list (spec, "The waiting list: two
  # choices", Joshua, 11 Dec 2026). A weekly class has a list for each week, so a place is that week's.
  #
  # Until WaitingList::STOPS_BEFORE the class, a place goes to the first in line who chose "Join
  # automatically", one at a time until no place is open or none of them is left (call). They are in
  # the class at once, pay by the usual rules, and are told (class_place_given), as the coach is
  # (class_joined).
  #
  # A place still open after that is said once to everyone else in line (class_place_open): those who
  # chose "Tell me when there's a place", and past STOPS_BEFORE everyone. The first of them to take it
  # has it (take), with the same hold and the same charge. They are told again once the class has been
  # full in between (TakePlaces).
  #
  # For a class within 6 days the card is held before the place is theirs, outside the coach's lock
  # because Airwallex can take seconds; the place is "giving" meanwhile and takes up no space. If the
  # card is declined, there is no card, or the person owes for something they had, someone joining
  # automatically is off the list, told (class_place_missed), and the next in line gets the place;
  # someone taking the place themself is told why on the page and stays in line. When the bank wants
  # to approve the payment they have the place, and until the usual deadline to approve it
  # (ClassPaymentsJob); past that deadline it goes to the next in line. A later class is held by
  # ClassPaymentsJob as usual, and a card declined then opens the place again.
  #
  # Someone whose account is switched off is off the list, as when it was switched off
  # (SwitchedOff::Close), and the next in line gets the place. They are told nothing, and their card
  # isn't tried.
  #
  # Someone given a place automatically can give it up free for FREE_FOR, however close the class is,
  # because they had no other chance to cancel. A place someone took themself follows the usual rules.
  class GivePlaces
    FREE_FOR = 1.hour
    # Another run is holding a card for a place that has been "giving" for less than this.
    # shortcut: one card is held at a time for a class, so with two places open a second person taking
    # one is asked to try again in a minute (class_place_busy); hold several at once when classes fill
    # fast enough for that to be seen.
    BUSY_FOR = 2.minutes

    # Why someone taking a place themself can't have it, by why the card couldn't be held: the
    # refusal's code and its Copy.
    NOT_HELD = { "no_card" => %w[card_needed class_card_needed], "declined" => %w[card_declined class_card_declined],
                 "approval" => %w[card_declined class_take_approval] }.freeze

    # A run that died half way leaves its places "giving": they are given up, and ClassPaymentsJob
    # lets go of what was held for them.
    def self.clear_stale(now:)
      GroupClassPlace.giving.where(updated_at: ..(now - 15.minutes)).update_all(status: "cancelled", updated_at: now)
    end

    def initialize(group_class, now:)
      @class = group_class
      @coach = group_class.coach_profile
      @now = now
    end

    # How many times a place was given automatically.
    def call
      given = 0
      while (step = CoachLock.with(@coach) { start })
        given += 1 if step == :given || (step.is_a?(GroupClassWait) && hold(step) == :given)
      end
      CoachLock.with(@coach) { tell_open }
      given
    rescue Payments::Unavailable
      # The same person is tried again on the next run.
      given
    end

    # One of this login's learners (Family) who is in line takes a place that is open. The place in
    # line, now given. Refused, and they stay in line: class_not_in_line, class_place_gone (it is
    # taken, or goes to someone automatically), class_place_busy (someone's card is being held for
    # it), account_stopped, payment_owed, card_needed, card_declined, card_hold_unavailable. Sent twice,
    # the second finds the place taken already and changes nothing.
    def take(user, learner_id)
      wait = nil
      step = CoachLock.with(@coach) do
        wait = WaitingList.mine(@class, user).includes(:learner, :payer).find_by(learner_id: learner_id.to_s)
        next :given if wait.nil? && (wait = WaitingList.given(@class, user, learner_id))

        refuse("class_not_in_line") unless wait
        refuse("class_place_busy") if busy?
        refuse("class_place_gone") unless open_place? && !WaitingList.ahead?(@class, @now)
        refuse("account_stopped") if BookingStop.stopped?(wait.payer) || off?(wait)
        refuse("payment_owed", "class_payment_owed") if Payments.on? && UnpaidCharge.owing_by?(wait.payer)
        refuse("card_needed", "class_card_needed") unless WaitingList.card?(wait.payer, @now)

        ready(wait, taken: true)
      end
      step = hold(wait, taken: true) unless step == :given
      refuse(*NOT_HELD.fetch(step, "class_place_gone")) unless step == :given
      wait
    rescue Payments::Unavailable
      refuse("card_hold_unavailable")
    end

    private

    # Inside the coach's lock: :given or :missed when that is settled already, the place in line when
    # a card must be held first, nil when there is nothing to give automatically.
    def start
      wait = (WaitingList.next_for(@class) if open_place? && WaitingList.gives?(@class, @now))
      return unless wait
      return pass_over(wait) if off?(wait)
      return miss(wait, "no_card") unless WaitingList.card?(wait.payer, @now)
      return miss(wait, "owed") if Payments.on? && UnpaidCharge.owing_by?(wait.payer)

      ready(wait)
    end

    # A place is there for the list: the class is to come and has space, no card is being held for a
    # place in it, and its time is still the coach's.
    def open_place?
      @class.reload
      Page.open?(@class, @now) && @class.joined < @class.capacity && !busy? && time_free?
    end

    def busy? = @class.places.giving.where(updated_at: (@now - BUSY_FOR)..).exists?

    # Whether the account that pays, or the learner's own, is switched off.
    def off?(wait) = [ wait.payer, wait.learner.user ].compact.uniq.any? { Identity::Access.refused?(_1) }

    # A one-off class everybody has left doesn't hold the coach's time, so it may have gone.
    def time_free?
      return true if @class.weekly? || @class.joined.positive?

      Requests::TimeCheck.refuse_unless_free!(@coach, @class.starts_at, @class.ends_at, except_class: @class)
      true
    rescue Requests::Refused
      false
    end

    # Inside the lock: the place is theirs at once (:given) when its money is held later; else it is
    # "giving" until their card is held (hold), and the place in line is handed back.
    def ready(wait, taken: false)
      return give(wait, taken: taken) unless Payments::ClassHold.due?(@class, @now)

      @class.places.find_or_initialize_by(learner: wait.learner).update!(payer: wait.payer, status: "giving", updated_at: @now)
      wait
    end

    # Outside the lock: holds the card for the place, then gives it if it is still there. :given, why
    # the card couldn't be held ("no_card", "declined", "approval"), or nil when the place has gone.
    def hold(wait, taken: false)
      place = @class.places.giving.includes(:payer, :group_class).find_by(learner: wait.learner)
      return unless place

      reason = why_not(place)
      result = CoachLock.with(@coach) do
        if reason
          miss(wait, reason) unless taken
          reason
        elsif still_there?(wait, taken)
          give(wait, taken: taken)
        end
      end
      let_go(place) unless result == :given
      result
    rescue Payments::Unavailable
      let_go(place) if place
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

    def still_there?(wait, taken)
      @class.reload
      wait.reload.status == "waiting" && Page.open?(@class, @now) && @class.joined < @class.capacity &&
        (taken || WaitingList.gives?(@class, @now))
    end

    # Not given after all: the place is nobody's again, and the money held for it is let go. A place
    # they cancelled late and still pay for keeps its hold.
    def let_go(place)
      GroupClassPlace.giving.where(id: place.id).update_all(status: "cancelled", updated_at: @now)
      return if place.reload.status != "cancelled" || place.late?

      place.card_payments.open.find_each { Payments::ReleaseHold.new(_1, now: @now).call }
    rescue Payments::Unavailable
      # ClassPaymentsJob lets it go.
      nil
    end

    # taken: they took it themself, so they aren't told again and get no free hour to give it up.
    def give(wait, taken: false)
      free_until = (@now + FREE_FOR unless taken)
      TakePlaces.call([ wait.learner ], payer: wait.payer, classes: [ @class ], now: @now, free_until: free_until)
      tell_given(wait, free_until) unless taken
      Notify.record(user: @coach.user, kind: "class_joined",
                    data: about(wait).except(:learner_name, :coach_name, :wait_id)
                                     .merge(learner_names: [ wait.learner.name ], payer_name: wait.payer.name, waiting_list: true,
                                            joined: @class.joined, capacity: @class.capacity))
      :given
    end

    def tell_given(wait, free_until)
      place = @class.places.confirmed.find_by(learner: wait.learner)
      data = about(wait).merge(place_id: place&.id, free_until: free_until.in_time_zone.iso8601)
      data[:amount_cents] = Price.most_cents(@class) if Payments.on?
      Notify.record(user: wait.payer, kind: "class_place_given", data: data)
    end

    # Inside the lock, once nobody is left to get it automatically: a place that is still open is said
    # to everyone else in line who could take it and hasn't been told of it, each payer once.
    def tell_open
      return unless open_place?

      takers = WaitingList.takers(@class).select { _1.told_at.nil? }
      takers = takers.reject(&:automatic?) if WaitingList.gives?(@class, @now)
      takers.group_by(&:payer).each do |payer, waits|
        next if Identity::Access.refused?(payer)

        Notify.record(user: payer, kind: "class_place_open",
                      data: about(waits.first).except(:learner_name).merge(learner_names: waits.map { _1.learner.name }))
      end
      GroupClassWait.where(id: takers.map(&:id)).update_all(told_at: @now)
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
        learner_name: wait.learner.name, coach_name: @coach.user.name, wait_id: wait.id }
    end

    # sentence: the Copy for it, when it isn't the code's own.
    def refuse(code, sentence = code)
      raise Requests::Refused.new(code, Copy.refusal(sentence))
    end
  end
end
