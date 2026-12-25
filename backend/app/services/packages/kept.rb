module Packages
  # An hour of a package that came back for 4 weeks because the coach cancelled its lesson (Credits::KEPT_SOURCE, M158), when
  # the payer's bank takes back what the package cost. It goes as the package's other credit does (Chargeback): not used, it
  # can't be booked with while the bank has the money, and comes back with the last day it had if the bank gives the money
  # back; used, the payer owes what it is worth.
  #
  # Once its coach has left it goes back as money: unused when HiCoach removes the coach (PayBack), and used when HiCoach
  # decides about its lesson for the student (Disagreements::GiveBack). The coach was paid for it as expired, or upfront, so
  # it always comes off the wallet, and the purchase's own sums stay as they are.
  module Kept
    # The package whose dispute this credit follows: its own, or the one the hour was first bought with.
    def self.purchase_id(batch) = batch.package_purchase_id || batch.kept_from_id

    def self.purchase(batch) = batch.package_purchase || batch.kept_from

    # Whether what a lesson gave when it was cancelled isn't there any more for that lesson: another has it, or it went back
    # as money.
    def self.gone?(batch) = batch.booked_minutes.positive? || batch.money_back_minutes.positive?

    # The minutes the payer's bank holds.
    def self.bank_minutes(batch) = batch.paid_back_minutes - batch.money_back_minutes

    def self.with_bank?(purchase_id) = CardDispute.where(package_purchase_id: purchase_id).where.not(package_purchase_id: nil).any? { Chargeback.taking?(_1) }

    def self.batches(purchase) = CreditBatch.where(kept_from_id: purchase.id)

    def self.used_minutes(purchase) = CreditUse.where(status: "used", credit_batch_id: batches(purchase).select(:id)).sum(:minutes)

    # Takes what isn't booked, or gives it back. Returns the minutes that moved, below zero when they came back. Under the
    # coach's lock (Chargeback.settle).
    def self.settle(purchase, taking:, now:)
      batches(purchase).includes(:credit_uses).sum do |batch|
        next 0 if batch.expires_on < Credits.today(now)

        before = batch.paid_back_minutes
        batch.update!(paid_back_minutes: taking ? batch.minutes - batch.booked_minutes : batch.money_back_minutes)
        Credits::TopUp.soon(batch) if batch.paid_back_minutes < before
        batch.paid_back_minutes - before
      end
    end
  end
end
