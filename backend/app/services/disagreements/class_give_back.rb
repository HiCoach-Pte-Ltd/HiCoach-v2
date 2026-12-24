module Disagreements
  # HiCoach decides for the student about their place in a group class: a lesson's rules (GiveBack), for the money of
  # that place alone. All of what the card paid for it goes back, or part of it in 5-minute steps, and the same amount
  # comes off the coach's wallet. Credit never pays for a class, so none comes back.
  #
  # A place a paid month covered goes back to the card the month was paid with, for the class's part of the month
  # (GroupClasses::Subscriptions.to_card).
  class ClassGiveBack < GiveBack
    def initialize(place, now:, by_hand_cents: 0)
      @by_hand_cents = by_hand_cents
      @lesson = place
      @class = place.group_class
      @now = now
    end

    def problem = GroupClasses::WasHeld.waits?(@class) ? GroupClasses::WasHeld::ASK_FIRST : super
    def credit_note = nil

    private

    def noun = "class"
    # What weather left of it is what was charged for.
    def length = @class.weather_played_minutes || @class.duration_minutes
    def share = @share ||= (@lesson.paid_month_share if @lesson.monthly)
    def months = share ? ClassMonth.where(share.class_month.slice(:group_class_series_id, :learner_id, :payer_id)) : ClassMonth.none
    def payer_name = Copy.first_name((share&.class_month || @lesson).payer.name)
    def charged_for? = share ? share.status != "back" : GroupClasses::Price.place_cents(@lesson).positive?

    def charge_to_come?
      return share.status == "kept" if share

      @lesson.card_payments.any?(&:held?) ||
        (Payments.on? && @class.settled_at.nil? && @lesson.to_pay? && charged_for? && charged.nil? && unpaid.nil?)
    end

    def disputed? = share ? CardDispute.where(class_month: months).any? { bank_or_refunded?(_1) } : super
    def bank_asks? = share ? CardDispute.where(class_month: months).any? { !_1.over? } : super
    def paid_in_old_app = nil

    def credit_paid_minutes = 0
    def given_batches = []
    def lock_credit = nil
    def settle_credit = nil

    # Less what went back by itself already.
    def paid_by_card_cents = share&.cents || super&.-(charged.earned_refunds.sum(&:amount_cents))
    def send_to_card(cents) = share ? GroupClasses::Subscriptions.to_card(months, cents) : super

    # Each minute's part of the price, half a cent rounded up. Its part of the distance charge goes back only with all of it.
    def card_cents(minutes, whole:)
      paid = paid_by_card_cents
      return paid if whole

      price = @class.surcharge_cents.positive? ? [ paid, GroupClasses::Price.due_cents(@class, GroupClasses::Price.cents(@class, @class.counted, trip: false)) ].min : paid
      (price * minutes * 2 + length) / (length * 2)
    end
  end
end
