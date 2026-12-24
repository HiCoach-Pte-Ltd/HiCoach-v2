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
# Each is added as its record is saved (its keep_money_lines), but a line that can't be saved never stops the charge or the refund
# it is about (keep). One can also be missing because the version before ran for some minutes of a release. The Month page
# says in red how much is missing, and BooksJob adds it every morning.
class MoneyMove < ApplicationRecord
  KINDS = %w[taken refunded by_hand covered disputed disputed_credit recorded paid_out was_credit was_fee].freeze

  # An amount of a record that its lines don't come to. model: "CardPayment".
  Missing = Data.define(:model, :id, :cents)

  # The student's bank has the money (CardDispute#money_taken?).
  BANK_HAS = "status NOT IN ('WON', 'REVERSED') AND (stage IN ('CHARGEBACK', 'PRE_ARBITRATION', 'ARBITRATION') OR (stage = 'PRE_CHARGEBACK' AND status IN ('ACCEPTED', 'LOST')))".freeze

  # What each record's lines have to come to, from the record alone.
  # A refund that belongs to left-over money can be settled, listed again and settled once more (CardRefund#list_again). The
  # record keeps only the last amount, so its lines can come to more than that, but not to less.
  # shortcut: the line of a second settlement that is no more than the first isn't missed. Compare them all once the record keeps each amount.
  DUE = <<~SQL.freeze
    SELECT 'CardPayment' AS model, p.id, 'taken' AS kind,
           CASE WHEN p.status IN ('charged', 'credited') OR p.taken_early_at IS NOT NULL THEN COALESCE(p.charged_cents, p.amount_cents) ELSE COALESCE(l.amount_cents, 0) END AS cents
    FROM card_payments p LEFT JOIN left_over_payments l ON l.card_payment_id = p.id
    UNION ALL
    SELECT 'CardRefund', id, 'refunded', CASE WHEN status IN ('sent', 'done') THEN amount_cents ELSE 0 END FROM card_refunds
    UNION ALL
    SELECT 'CardRefund', id, 'covered', CASE WHEN settled_at IS NULL THEN 0 ELSE amount_cents - COALESCE(hicoach_paid_cents, amount_cents) END FROM card_refunds
    UNION ALL
    SELECT 'CardRefund', id, 'by_hand', COALESCE(hicoach_paid_cents, amount_cents) FROM card_refunds
    WHERE settled_at IS NOT NULL AND id NOT IN (SELECT card_refund_id FROM left_over_payments WHERE card_refund_id IS NOT NULL)
    UNION ALL
    SELECT 'CardRefund', r.id, 'by_hand', GREATEST(COALESCE(r.hicoach_paid_cents, r.amount_cents), (SELECT SUM(m.cents) FROM money_moves m WHERE m.record_id = r.id AND m.kind = 'by_hand'))
    FROM card_refunds r WHERE r.settled_at IS NOT NULL AND r.id IN (SELECT card_refund_id FROM left_over_payments WHERE card_refund_id IS NOT NULL)
    UNION ALL
    SELECT 'LeftOverPayment', id, 'settled', CASE WHEN settled_at IS NULL THEN by_hand_cents ELSE amount_cents END FROM left_over_payments
    UNION ALL
    SELECT 'CardDispute', id, 'disputed', CASE WHEN #{BANK_HAS} THEN amount_cents ELSE 0 END FROM card_disputes
    UNION ALL
    SELECT 'CardDispute', id, 'recorded', refunded_cents FROM card_disputes
    UNION ALL
    SELECT 'CardDispute', d.id, 'disputed_credit', d.credit_cents FROM card_disputes d JOIN package_purchases k ON k.id = d.package_purchase_id AND k.payout = 'per_lesson'
    UNION ALL
    SELECT 'Payout', id, 'paid_out', CASE WHEN airwallex_id IS NOT NULL AND status <> 'failed' THEN amount_cents ELSE 0 END FROM payouts
  SQL
  private_constant :BANK_HAS, :DUE

  validates :kind, inclusion: { in: KINDS }

  # The amounts that lines are missing for, or don't match.
  def self.missing
    connection.select_rows(<<~SQL).map { |model, id, cents| Missing.new(model, id, cents.to_i) }
      WITH due AS (#{DUE}),
      kept AS (SELECT record_id, kind, SUM(cents) AS cents FROM money_moves GROUP BY record_id, kind
               UNION ALL SELECT record_id, 'settled', SUM(cents) FROM money_moves WHERE kind IN ('by_hand', 'covered') GROUP BY record_id)
      SELECT due.model, due.id, ABS(due.cents - COALESCE(kept.cents, 0)) FROM due LEFT JOIN kept ON kept.record_id = due.id AND kept.kind = due.kind
      WHERE due.cents <> COALESCE(kept.cents, 0) ORDER BY due.model, due.id
    SQL
  end

  # Adds what is missing. A payment's money counts on the day it was taken, and all else from now. Returns what still is.
  def self.add_missing
    missing.uniq(&:id).each do |gap|
      record = gap.model.constantize.find(gap.id)
      record.with_lock { record.keep_money_lines(late: true) }
    end
    missing
  end

  # Adds a record's lines as it is saved. One that can't be added is reported and stops nothing: the money has moved
  # already, and HiCoach has to know of it whatever happens to these lines. When the connection is lost, the whole save goes with
  # it, and nothing that follows is saved either (config/initializers/lost_transaction.rb).
  # A save that changes nothing locks nothing, so add_missing could add the same line at the same moment: it adds none.
  def self.keep(record)
    return unless record.saved_changes?

    transaction(requires_new: true) { record.keep_money_lines }
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { month_line_missing: "#{record.class.name} #{record.id}", what_it_means: "Unless the connection to the database was lost, the charge, refund, dispute or payout is saved without its line. BooksJob adds it in the morning" })
  end

  # Airwallex took this payment's money. Only the first time it is known counts.
  def self.took(payment, cents, at)
    create!(record_id: payment.id, kind: "taken", cents: cents, moved_at: at) unless uncached { exists?(record_id: payment.id, kind: "taken") }
  end

  # Staff settled this refund or left-over money: given_cents of it by HiCoach now, and the rest by the student's bank.
  def self.settled(record, given_cents)
    create!(record_id: record.id, kind: "by_hand", cents: given_cents, moved_at: record.settled_at) if given_cents.positive?
  end

  def self.kept(record, kind) = uncached { where(record_id: record.id, kind: kind).sum(:cents) }

  # Adds what is missing for this record's lines to come to cents.
  def self.follow(record, kind, cents)
    change = cents - kept(record, kind)
    create!(record_id: record.id, kind: kind, cents: change, moved_at: Time.current) unless change.zero?
  end
end
