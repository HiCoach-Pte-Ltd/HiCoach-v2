module Payments
  # Holds the card for one student's place in a group class (spec, "Paying per class, the hold",
  # Joshua, 11 Dec 2026): the most the place could cost, because the price depends on how many
  # come. It is placed 6 days before the class, or on joining a nearer one (GroupClasses::Join);
  # when the class ends the real price is charged from it (ClassCharge). It works as a lesson's
  # hold does (PlaceHold).
  class ClassHold < PlaceHold
    # The holds are settled this long before the 8 pm check for too few students
    # (GroupClasses::MinimumCheck), so it counts only places that are paid for.
    BEFORE_NIGHT_CHECK = 1.hour

    def self.due?(group_class, now)
      Payments.on? && group_class.starts_at > now && group_class.starts_at <= now + Lessons::Payment::HOLD_DAYS_BEFORE.days
    end

    # A place still without its hold then is given up (GroupClasses::PlaceLost): 24 hours before
    # the class, when free cancellation ends, or an hour before the 8 pm check, whichever is first.
    def self.deadline(group_class)
      [ group_class.starts_at - DEADLINE_BEFORE, group_class.cancellation_window_closes_at,
        group_class.night_check_at - BEFORE_NIGHT_CHECK ].min
    end

    # A place's last try when Airwallex can't be reached. It never waits past the check for too few students, which counts
    # only places that are paid for.
    def self.last_try(group_class) = [ super, group_class.night_check_at - BEFORE_NIGHT_CHECK ].min

    # amount_cents: the real price, when the class is over and its price is known.
    def initialize(place, now:, amount_cents: GroupClasses::Price.most_for(place.group_class, place.learner_id))
      super(place, now: now, payer: place.payer)
      @amount_cents = amount_cents
    end

    private

    def occasion = @lesson.group_class
    def what_for = { group_class_place: @lesson, amount_cents: @amount_cents }
    def name = "class"

    # A child's other parent took the place before and gave it up: their hold is let go. Money Airwallex took from them
    # can't be: staff have it on their list, and the place gets a payment of its own.
    def open_payment
      payment = super
      return payment if payment.nil? || payment.payer_id == @payer.id
      return payment.left_to_staff!(now: @now) && nil if payment.left_over_payment

      ReleaseHold.new(payment, now: @now).call
      nil
    rescue Unavailable
      raise unless payment && payment.payer_id != @payer.id && set_aside?(payment)
    end

    # Airwallex won't let go what it took, where it was only to hold it. It goes back to whoever paid it (Sync,
    # PlaceMoneyBack); it was never this payer's, so their own card is held as if it weren't there.
    def set_aside?(payment)
      return false unless payment.intent_id && gateway.intent(payment.intent_id).status == "SUCCEEDED"

      Sync.new(payment, now: @now).call
      payment.with_lock do
        next false unless payment.status == "needs_action" && payment.left_over_payment

        payment.update!(status: "released", settled_at: @now)
      end
    end
  end
end
