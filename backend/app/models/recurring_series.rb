class RecurringSeries < ApplicationRecord
  include CancellationWindow
  include AsksForClass

  REPEATS = %w[weekly].freeze
  # waiting_for_student: sent by the coach as a lesson link, not confirmed yet. ended: its end date
  # has passed and none of its lessons is still to come (Series::Extend). class_made: it asked for a
  # weekly group class, and the coach accepted it (AsksForClass).
  STATUSES = %w[waiting_for_coach waiting_for_student active declined cancelled ended class_made].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :learner

  # A weekly lesson has no fee of its own: each lesson or class it makes takes the fee in force when it is
  # made (HasFee). What it would cost before the coach answers is said at the fee in force now.
  def fee = Fees.now

  # A series sent as a link for a "New student" has no payer until someone claims it, and stays without
  # one if it closes unclaimed.
  belongs_to :payer, class_name: "User", optional: true
  # A rise the student has been told of that hasn't started: next_rate_cents from next_rate_from.
  belongs_to :price_change, optional: true
  # The place picked from Google's suggestions; nil for a place that was only typed.
  belongs_to :place, optional: true
  # The weekly group class the request became.
  belongs_to :group_class_series, optional: true
  has_many :lessons, dependent: :nullify
  # The promo code the weekly lesson was asked for with, and the payer's use of it.
  belongs_to :promo_code, optional: true
  has_one :promo_code_use, dependent: :destroy
  # The most one of HiCoach's codes takes off each of its lessons, as on a Lesson.
  attribute :promo_most_cents, default: -> { PromoCodes::HICOACH_MOST_CENTS }
  has_one :lesson_link, dependent: :destroy
  has_many :series_periods, dependent: :destroy
  has_many :series_weeks, dependent: :destroy
  has_many :notifications, dependent: :nullify

  validates :weekday, inclusion: { in: 1..7 }
  validates :start_minute, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1440 }
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :repeats, inclusion: { in: REPEATS }
  validates :status, inclusion: { in: STATUSES }
  validates :starts_on, presence: true
  validates :payer, presence: true, unless: -> { %w[waiting_for_student cancelled].include?(status) }
  # Snapshots taken when the series is booked, copied onto each lesson it creates.
  validates :rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :next_rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :weather_step_minutes, inclusion: { in: WeatherReport::STEPS }
  validates :court_booker, inclusion: { in: Lesson::COURT_BOOKERS }, allow_nil: true
  # ends_on: the usual date of the last week, for a weekly lesson that stops where one of the coach's
  # weekly group classes starts (spec, "Weekly classes", 8 Dec 2026); nil runs until it is cancelled.
  validate :ends_on_or_after_first_week

  # A request declined, lapsed or taken back gives its promo code's use back (PromoCodes::Uses).
  after_save -> { PromoCodes::Uses.settle_series(self) }, if: :saved_change_to_status?

  # The first lesson's usual date: starts_on, or the first of the series' weekday after it (a Singapore date).
  def first_usual_date
    starts_on + ((weekday - starts_on.cwday) % 7)
  end

  # The first lesson's usual start, Singapore time.
  def first_starts_at
    first_usual_date.in_time_zone + start_minute.minutes
  end

  # The hourly rate of the series' lesson starting at starts_at: a planned rise's rate from the time
  # it starts, otherwise the series' rate.
  def rate_for(starts_at)
    next_rate_from && starts_at >= next_rate_from ? next_rate_cents : rate_cents
  end

  # The promo code for the week whose usual start this is, or nil (rule 4). "The first lesson only" is the
  # first lesson the weekly lesson makes, so a first week lost to a holiday doesn't lose the discount; another
  # time picked for a skipped week counts as that lesson unless the coach declined it or it was cancelled. A
  # set number of weeks is counted on the calendar from the first lesson's usual day; no number is every lesson.
  def promo_code_for(usual_starts_at)
    # One of HiCoach's codes can be for some lesson days and times only: each week is asked on its own.
    return unless promo_code && PromoCodes::Find.lesson_time?(promo_code, usual_starts_at)

    weeks = promo_code.weekly_weeks
    return promo_code if weeks.nil?

    covered = weeks == 1 ? first_code_free? : usual_starts_at < first_starts_at + weeks.weeks
    promo_code if covered
  end

  # The same, as the coach's earning sees it: one of HiCoach's codes takes nothing off what the coach gets.
  def coach_promo_code_for(usual_starts_at) = promo_code_for(usual_starts_at)&.then { _1 unless _1.hicoach? }

  # No lesson has taken a "first lesson only" code yet.
  def first_code_free?
    made_up = Lesson.where(make_up_series_id: id).where.not(status: %w[declined cancelled])
    lessons.or(made_up).where.not(promo_code_id: nil).none?
  end

  # A planned rise that has started becomes the series' rate: settle_rate! saves it.
  def settle_rate(now)
    return unless next_rate_from && next_rate_from <= now

    assign_attributes(rate_cents: next_rate_cents, next_rate_cents: nil, next_rate_from: nil, price_change: nil)
  end

  def settle_rate!(now)
    settle_rate(now)
    save! if has_changes_to_save?
  end

  # A weekly lesson the coach booked as confirmed (Lessons::BookConfirmed) is free to cancel until 24
  # hours after the one who pays was told (coach_confirmed_at); nil for every other.
  def free_cancel_until = coach_confirmed_at && coach_confirmed_at + Lessons::BookConfirmed::FREE_FOR

  # The coach answers a series request by its first lesson's deadline, the booking rule (Lesson.answer_by_for).
  def answer_by
    Lesson.answer_by_for(first_starts_at, asked_at: created_at)
  end

  private

  def ends_on_or_after_first_week
    errors.add(:ends_on, "can't be before the first lesson") if ends_on && starts_on && weekday && ends_on < first_usual_date
  end
end
