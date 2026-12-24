# One time that money left HiCoach, or came back: cents is above zero when it left and below when it came back ("taken" is
# the other way round: what came in). A line is
# only ever added, so what a closed month's figures count stays as it was, whatever happens to its money later
# (Admin::MonthFigures). moved_at is when HiCoach heard of it. day_known is false for what had moved before these lines
# were kept: its day is the refund's or the dispute's own.
#
# kind, and whose id record_id is:
# - taken: a CardPayment whose money Airwallex took, once. The payment and its LeftOverPayment can change later.
# - refunded: a CardRefund that Airwallex has. It comes back when it fails.
# - disputed: a CardDispute the student's bank has the money of. It comes back when it is won or dropped.
# - disputed_credit: the unused credit "Paid per lesson" that a CardDispute took, which the coach isn't paid.
# - by_hand: a CardRefund or LeftOverPayment that staff settled themselves: what HiCoach gave the student of it.
# - covered: the rest of it, which the student's bank gave them. It comes back when the bank gives HiCoach the money back and
#   the refund is listed again (Payments::Chargeback#list_again).
# - recorded: a CardDispute for which HiCoach made a refund in Airwallex's web app, as staff recorded it.
# - paid_out: a Payout that Airwallex has.
# - was_credit, was_fee: the CardPayment of a lesson that was called off and booked again. Its money was credit in
#   between: the coach's part of it, and HiCoach's fee (Payments::TakenEarly.take_back).
#
# shortcut: a refund, dispute or payout that the version before saves in the minutes of a release gets its line the next time
# it is saved; look for those without one once a day if there is ever such a one.
class MoneyMove < ApplicationRecord
  KINDS = %w[taken refunded by_hand covered disputed disputed_credit recorded paid_out was_credit was_fee].freeze

  validates :kind, inclusion: { in: KINDS }

  # Airwallex took this payment's money. Only the first time it is known counts.
  def self.took(payment, cents, at)
    create!(record_id: payment.id, kind: "taken", cents: cents, moved_at: at) unless uncached { exists?(record_id: payment.id, kind: "taken") }
  end

  # Staff settled this refund or left-over money: given_cents of it by HiCoach now, and the rest by the student's bank.
  def self.settled(record, given_cents)
    create!(record_id: record.id, kind: "by_hand", cents: given_cents, moved_at: record.settled_at) if given_cents.positive?
  end

  # Adds what is missing for this record's lines to come to cents.
  def self.follow(record, kind, cents)
    change = cents - uncached { where(record_id: record.id, kind: kind).sum(:cents) }
    create!(record_id: record.id, kind: kind, cents: change, moved_at: Time.current) unless change.zero?
  end
end
