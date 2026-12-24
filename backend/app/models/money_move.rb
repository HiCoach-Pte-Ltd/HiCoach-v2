# One time that money left HiCoach, or came back: cents is above zero when it left and below when it came back. A line is
# only ever added, so what a closed month's figures count stays as it was, whatever happens to its money later
# (Admin::MonthFigures). moved_at is when HiCoach heard of it. day_known is false for what had moved before these lines
# were kept: its day is the refund's or the dispute's own.
#
# kind, and whose id record_id is:
# - refunded: a CardRefund that Airwallex has. It comes back when it fails.
# - disputed: a CardDispute the student's bank has the money of. It comes back when it is won or dropped.
# - disputed_credit: the unused credit "Paid per lesson" that a CardDispute took, which the coach isn't paid.
# - paid_out: a Payout that Airwallex has.
# - was_credit, was_fee: the CardPayment of a lesson that was called off and booked again. Its money was credit in
#   between: the coach's part of it, and HiCoach's fee (Payments::TakenEarly.take_back).
#
# shortcut: a refund, dispute or payout that the version before saves in the minutes of a release gets its line the next time
# it is saved; look for those without one once a day if there is ever such a one.
class MoneyMove < ApplicationRecord
  KINDS = %w[refunded disputed disputed_credit paid_out was_credit was_fee].freeze

  validates :kind, inclusion: { in: KINDS }

  # Adds what is missing for this record's lines to come to cents.
  def self.follow(record, kind, cents)
    change = cents - uncached { where(record_id: record.id, kind: kind).sum(:cents) }
    create!(record_id: record.id, kind: kind, cents: change, moved_at: Time.current) unless change.zero?
  end
end
