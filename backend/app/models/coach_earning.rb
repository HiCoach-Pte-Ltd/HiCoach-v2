# Money a coach has earned, after fees, in integer cents. The wallet is these minus withdrawals.
# A chargeback is an earning below zero, the disputed amount the student's bank took back (less what a refund of the
# same payment had taken off already), and
# chargeback_returned puts it back when the dispute is won or dropped (Payments::Chargeback); both
# belong to their CardDispute. For a disputed package they are what its unused credit was worth to the
# coach, when it was "Paid upfront", and belong to its PackagePurchase too (Packages::Chargeback).
# A refund is below zero too: what HiCoach gave back to the student after
# a disagreement (Disagreements::GiveBack). So is package_paid_back: what the unused credit of a
# "Paid upfront" package was worth when the coach was removed (Packages::PayBack). Package money belongs to its PackagePurchase (Packages::Earn).
# A class_charge is one student's payment for their place in a group class (GroupClassPlace), and a
# class_month is one class's share of what a student pays monthly (GroupClasses::Subscriptions).
# A promo_code is HiCoach's part of a lesson booked with one of HiCoach's own codes (PromoCodes::HicoachPays).
class CoachEarning < ApplicationRecord
  include ForLessonOrClass

  SOURCES = %w[lesson_charge cancellation_charge class_charge class_month package_upfront package_credit_used package_credit_expired chargeback
               chargeback_returned refund package_paid_back promo_code].freeze

  # When an earning counts, for the monthly figures and the yearly statement (Joshua, 23 Dec 2026): money taken as a
  # lesson or class ended counts from its start, so 11:00 pm to midnight on 31 December is December's, though the card is
  # charged after midnight. Everything else counts when it happened: a cancellation charge, a refund, a disputed payment,
  # package money, and a lesson paid more than a day after it ended (an unpaid one, or one HiCoach decided about later).
  # What is paid, and when, never follows from it.
  COUNTS_AT = Arel.sql(<<~SQL.squish)
    COALESCE(
      (SELECT lessons.starts_at FROM lessons WHERE lessons.id = coach_earnings.lesson_id
         AND (coach_earnings.source IN ('lesson_charge', 'package_credit_used') OR (coach_earnings.source = 'promo_code' AND lessons.status = 'completed'))
         AND coach_earnings.earned_at < lessons.ends_at + interval '1 day'),
      (SELECT group_classes.starts_at FROM group_class_places JOIN group_classes ON group_classes.id = group_class_places.group_class_id
         WHERE group_class_places.id = coach_earnings.group_class_place_id AND coach_earnings.source IN ('class_charge', 'class_month')
         AND coach_earnings.earned_at < group_classes.ends_at + interval '1 day'),
      coach_earnings.earned_at)
  SQL
  # The same in Singapore, for date_trunc.
  COUNTS_AT_LOCAL = "(#{COUNTS_AT}) AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore'".freeze

  # range: of times, with or without a start or an end.
  scope :counted_in, lambda { |range|
    list = range.begin ? where("#{COUNTS_AT} >= ?", range.begin) : all
    list = list.where("#{COUNTS_AT} #{range.exclude_end? ? '<' : '<='} ?", range.end) if range.end
    list
  }

  # The Singapore day the first of them counts on, or nil.
  def self.first_counted_on = minimum(COUNTS_AT)&.in_time_zone&.to_date

  belongs_to :coach_profile
  belongs_to :withdrawal, optional: true
  belongs_to :card_dispute, optional: true
  belongs_to :package_purchase, optional: true

  validates :amount_cents, numericality: { only_integer: true }
  validates :source, inclusion: { in: SOURCES }
  validates :earned_at, presence: true
end
