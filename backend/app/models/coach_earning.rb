# Money a coach has earned, after fees, in integer cents. The wallet is these minus withdrawals.
# A chargeback is an earning below zero, the disputed amount the student's bank took back (less what a refund of the
# same payment had taken off already), and
# chargeback_returned puts it back when the dispute is won or dropped (Payments::Chargeback); both
# belong to their CardDispute. For a disputed package they are what its unused credit was worth to the
# coach, when it was "Paid upfront", and belong to its PackagePurchase too (Packages::Chargeback).
# A refund is below zero too: what HiCoach gave back to the student after
# a disagreement (Disagreements::GiveBack), and refund_made_up is what HiCoach paid the coach of it when staff had sent back
# too much (Disagreements::MakeUp). So is package_paid_back: what the unused credit of a
# "Paid upfront" package was worth when the coach was removed (Packages::PayBack). Package money belongs to its PackagePurchase (Packages::Earn).
# A class_charge is one student's payment for their place in a group class (GroupClassPlace), and a
# class_month is one class's share of what a student pays monthly (GroupClasses::Subscriptions).
# A promo_code is HiCoach's part of a lesson booked with one of HiCoach's own codes (PromoCodes::HicoachPays). With a
# PackagePurchase it is for credit the lesson used, which was money taken early for a lesson booked with the code.
# promo_code_returned is below zero: what comes off that part when a renewed package's credit pays the lesson.
class CoachEarning < ApplicationRecord
  include ForLessonOrClass

  SOURCES = %w[lesson_charge cancellation_charge class_charge class_month package_upfront package_credit_used package_credit_expired chargeback
               chargeback_returned refund refund_made_up package_paid_back promo_code promo_code_returned].freeze

  # When an earning counts, for the monthly figures and the yearly statement (Joshua, 23 Dec 2026): money taken as a
  # lesson or class ended (at_end?) counts from its start, so 11:00 pm to midnight on 31 December is December's, though
  # the card is charged after midnight. Everything else counts when it happened: a cancellation's charge (by card, or
  # with credit), a refund, a disputed payment, package money, and a lesson paid more than a day after it ended (an
  # unpaid one, or one HiCoach decided about later). What is paid, and when, never follows from it.
  # It reads the lesson and the class, so ask for them with it (counted_in, with_occasion).
  COUNTS_AT = Arel.sql(<<~SQL.squish)
    CASE
      WHEN (coach_earnings.source = 'lesson_charge'
            OR (coach_earnings.source IN ('package_credit_used', 'promo_code', 'promo_code_returned') AND lessons.status = 'completed'))
        AND coach_earnings.earned_at < lessons.ends_at + interval '1 day' THEN lessons.starts_at
      WHEN (coach_earnings.source = 'class_month' OR (coach_earnings.source = 'class_charge' AND group_classes.status = 'open'))
        AND coach_earnings.earned_at < group_classes.ends_at + interval '1 day' THEN group_classes.starts_at
      ELSE coach_earnings.earned_at
    END
  SQL
  # The same in Singapore, for date_trunc.
  COUNTS_AT_LOCAL = "(#{COUNTS_AT}) AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore'".freeze
  # An earning counts within this of when it happened: a lesson or class is shorter than a day, and is paid within one.
  COUNTS_WITHIN = 2.days

  scope :with_occasion, -> { left_joins(:lesson, group_class_place: :group_class) }

  # range: of times, with or without a start or an end. The dates of the earnings themselves are narrowed first, so that
  # a month reads a month's rows by their index, not all the coach's.
  scope :counted_in, lambda { |range|
    near = Range.new(range.begin && (range.begin - COUNTS_WITHIN), range.end && (range.end + COUNTS_WITHIN))
    with_occasion.where(earned_at: near).where(COUNTS_AT.between(range))
  }

  # The Singapore day the first of them counts on, or nil.
  def self.first_counted_on
    first = minimum(:earned_at) or return
    with_occasion.where(earned_at: ..(first + COUNTS_WITHIN)).minimum(COUNTS_AT).in_time_zone.to_date
  end

  # Taken as the lesson or class ended, whoever was there: not for a cancellation. As COUNTS_AT has it.
  def at_end?
    case source
    when "lesson_charge", "class_month" then true
    when "package_credit_used", "promo_code", "promo_code_returned" then lesson&.status == "completed"
    when "class_charge" then group_class_place.group_class.status == "open"
    else false
    end
  end

  # The code a promo_code entry is for.
  def promo_code = (package_purchase&.card_payment || self).lesson&.promo_code

  belongs_to :coach_profile
  belongs_to :withdrawal, optional: true
  belongs_to :card_dispute, optional: true
  belongs_to :package_purchase, optional: true

  validates :amount_cents, numericality: { only_integer: true }
  validates :source, inclusion: { in: SOURCES }
  validates :earned_at, presence: true
end
