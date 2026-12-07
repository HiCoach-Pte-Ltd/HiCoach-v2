# A coach's new hourly rate for one sport (spec, "Recurring lessons" and "Coach set-up, 7 Dec 2026").
# The rate is for new bookings at once. It also reaches the recurring classes the coach picked (all,
# some or none): a rise from rises_from, at least 14 days after the students are told, and a drop at
# once, from each class's next lesson. Lessons already booked one-off, and lesson links already sent,
# keep their price. Each series waiting for this change's rise points here until the rise starts or
# the coach calls it off.
class PriceChange < ApplicationRecord
  APPLIES_TO = %w[new_bookings all_series some_series].freeze
  NOTICE_DAYS = 14

  belongs_to :coach_profile
  belongs_to :sport
  has_many :waiting_series, class_name: "RecurringSeries", dependent: :nullify

  validates :applies_to, inclusion: { in: APPLIES_TO }
  validates :rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # The first day a rise told at `now` can start: the first whole Singapore day that begins 14 days or
  # more after it. Told on Sat 12 Dec at 8:45 am, a rise can start on Sun 27 Dec.
  def self.earliest_rise_on(now)
    now.in_time_zone.to_date + NOTICE_DAYS + 1
  end
end
