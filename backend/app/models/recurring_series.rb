class RecurringSeries < ApplicationRecord
  REPEATS = %w[weekly].freeze
  STATUSES = %w[waiting_for_coach active declined cancelled].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :learner
  belongs_to :payer, class_name: "User"
  has_many :lessons, dependent: :nullify

  validates :weekday, inclusion: { in: 1..7 }
  validates :start_minute, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1440 }
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :repeats, inclusion: { in: REPEATS }
  validates :status, inclusion: { in: STATUSES }

  # The first lesson's date: the one the series was asked to start on, else the first matching
  # weekday on or after the day it was asked for (Singapore dates).
  def first_date
    starts_on || (created_at.to_date + ((weekday - created_at.to_date.cwday) % 7))
  end

  def first_starts_at
    first_date.in_time_zone + start_minute.minutes
  end
end
