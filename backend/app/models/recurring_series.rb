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
  validates :starts_on, presence: true

  # A series request always says when it starts (a Singapore date).
  def first_starts_at
    starts_on.in_time_zone + start_minute.minutes
  end
end
