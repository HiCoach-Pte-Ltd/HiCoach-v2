module Payments
  # Takes the money for one student's place in a group class once it has ended (spec, "Paying per
  # class, the hold"): the price for the number who came, from the hold for the most it could cost.
  # The rest of the hold goes back to the card. It records the coach's earning as a lesson's charge
  # does (Charge).
  class ClassCharge < Charge
    private

    # What an unpaid place owes was settled when the class ended.
    def amount = @amount ||= @lesson.unpaid_charge&.amount_cents || GroupClasses::Price.place_cents(@lesson)
    def hold_now = ClassHold.new(@lesson, now: @now, amount_cents: amount).call
    # It goes back to the card, as the rest of a hold does (CardRefundsJob sends it).
    def leave(payment, cents) = (payment.card_refunds.create!(amount_cents: cents) if cents.positive?)
    # shortcut: money held for a class and all taken, with Airwallex's message lost, isn't recorded above the price here. Send
    # the rest back with leave (M141), as money taken early.
    def more_taken(_cents, _taken) = 0
    # A place has no cancellation of its own to be charged for.
    def dropped = nil
  end
end
