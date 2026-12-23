module Packages
  # An hour of a package that came back for 4 weeks because the coach cancelled its lesson (Credits::KEPT_SOURCE, M158), when
  # the payer's bank takes back what the package cost. It goes as the package's other credit does (Chargeback): not used, it
  # can't be booked with while the bank has the money, and comes back with the last day it had if the bank gives the money
  # back; used, the payer owes what it is worth.
  #
  # shortcut: an hour made of two packages' credit follows neither. Worth doing when a lesson paid by two expired packages
  # is cancelled by the coach and one of them is disputed.
  module Kept
    # The package whose dispute this credit follows: its own, or the one the hour was first bought with.
    def self.purchase_id(batch)
      return batch.package_purchase_id unless batch.source == Credits::KEPT_SOURCE

      ids = CreditUse.where(lesson_id: batch.lesson_id, status: "returned").joins(:credit_batch)
                     .where("credit_batches.expires_on < ?", Credits.today(batch.added_at)).distinct.pluck("credit_batches.package_purchase_id")
      ids.first if ids.one?
    end

    def self.batches(purchase)
      lessons = CreditUse.where(status: "returned").joins(:credit_batch).where(credit_batches: { package_purchase_id: purchase.id })
      CreditBatch.where(source: Credits::KEPT_SOURCE, lesson_id: lessons.select(:lesson_id)).select { purchase_id(_1) == purchase.id }
    end

    def self.used_minutes(purchase) = batches(purchase).sum { |batch| batch.credit_uses.select { _1.status == "used" }.sum(&:minutes) }

    # Takes what isn't booked, or gives it back. Returns the minutes that moved, below zero when they came back. Under the
    # coach's lock (Chargeback.settle).
    def self.settle(purchase, taking:, now:)
      batches(purchase).sum do |batch|
        next 0 if batch.expires_on < Credits.today(now)

        before = batch.paid_back_minutes
        batch.update!(paid_back_minutes: taking ? batch.minutes - batch.booked_minutes : 0)
        Credits::TopUp.soon(batch) if batch.paid_back_minutes < before
        batch.paid_back_minutes - before
      end
    end
  end
end
