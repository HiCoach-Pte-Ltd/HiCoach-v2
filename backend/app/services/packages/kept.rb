module Packages
  # An hour of a package that came back for 4 weeks because the coach cancelled its lesson (Credits::KEPT_SOURCE, M158), when
  # the payer's bank takes back what the package cost. It goes as the package's other credit does (Chargeback): not used, it
  # can't be booked with while the bank has the money, and comes back with the last day it had if the bank gives the money
  # back; used, the payer owes what it is worth.
  module Kept
    # The package whose dispute this credit follows: its own, or the one the hour was first bought with.
    def self.purchase_id(batch) = batch.package_purchase_id || batch.kept_from_id

    def self.with_bank?(purchase_id) = CardDispute.where(package_purchase_id: purchase_id).where.not(package_purchase_id: nil).any? { Chargeback.taking?(_1) }

    def self.batches(purchase) = CreditBatch.where(kept_from_id: purchase.id)

    def self.used_minutes(purchase) = CreditUse.where(status: "used", credit_batch_id: batches(purchase).select(:id)).sum(:minutes)

    # Takes what isn't booked, or gives it back. Returns the minutes that moved, below zero when they came back. Under the
    # coach's lock (Chargeback.settle).
    def self.settle(purchase, taking:, now:)
      batches(purchase).includes(:credit_uses).sum do |batch|
        next 0 if batch.expires_on < Credits.today(now)

        before = batch.paid_back_minutes
        batch.update!(paid_back_minutes: taking ? batch.minutes - batch.booked_minutes : 0)
        Credits::TopUp.soon(batch) if batch.paid_back_minutes < before
        batch.paid_back_minutes - before
      end
    end
  end
end
