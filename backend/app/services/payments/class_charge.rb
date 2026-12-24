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
    # shortcut: what was taken for a class above its price isn't recorded here, until M127 and M141 are answered.
    def more_taken(_cents, _taken) = 0
    # A place has no cancellation of its own to be charged for.
    def dropped = nil
  end
end
