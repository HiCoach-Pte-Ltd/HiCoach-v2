class RecurringSeries < ApplicationRecord
  REPEATS = %w[weekly].freeze
  # waiting_for_student: sent by the coach as a lesson link, not confirmed yet.
  STATUSES = %w[waiting_for_coach waiting_for_student active declined cancelled].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :learner
  # A series sent as a link for a "New student" has no payer until someone claims it, and stays without
  # one if it closes unclaimed.
  belongs_to :payer, class_name: "User", optional: true
  has_many :lessons, dependent: :nullify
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
  validates :cancellation_window_hours, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :reserved_credit_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :court_booker, inclusion: { in: Lesson::COURT_BOOKERS }, allow_nil: true

  # The first lesson's usual date: starts_on, or the first of the series' weekday after it (a Singapore date).
  def first_usual_date
    starts_on + ((weekday - starts_on.cwday) % 7)
  end

  # The first lesson's usual start, Singapore time.
  def first_starts_at
    first_usual_date.in_time_zone + start_minute.minutes
  end

  # The coach answers a series request by its first lesson's deadline, the booking rule (Lesson.answer_by_for).
  def answer_by
    Lesson.answer_by_for(first_starts_at, asked_at: created_at)
  end
end
