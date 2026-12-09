class Lesson < ApplicationRecord
  include CancellationWindow

  STATUSES = %w[waiting_for_coach waiting_for_student confirmed completed cancelled declined].freeze
  COURT_BOOKERS = %w[student coach].freeze
  CREATED_VIA = %w[student_booking chat_card payment_link series].freeze
  OPEN_STATUSES = %w[waiting_for_coach waiting_for_student confirmed].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :learner
  # A lesson link for a "New student" waits for the student with no payer until someone claims it, and
  # stays without one if it closes unclaimed.
  belongs_to :payer, class_name: "User", optional: true
  belongs_to :recurring_series, optional: true
  # The place picked from Google's suggestions; nil for a place that was only typed.
  belongs_to :place, optional: true
  has_one :lesson_link, dependent: :destroy
  has_many :reschedule_requests, dependent: :destroy
  has_one :cancellation, dependent: :destroy
  has_many :card_payments, dependent: :destroy
  has_one :unpaid_charge, dependent: :destroy
  has_one :penalty_point, dependent: :destroy
  has_one :weather_report, dependent: :destroy
  has_one :credit_refund, dependent: :destroy
  # The credit the lesson takes, and the credit given back for it (Credits::Settle).
  has_many :credit_uses, dependent: :destroy
  has_many :credit_batches, dependent: :nullify
  # A series week keeps its record, and a notification its text, if the lesson goes.
  has_many :series_weeks, dependent: :nullify
  has_many :notifications, dependent: :nullify

  validates :starts_at, :ends_at, presence: true
  validates :payer, presence: true, unless: -> { created_via == "payment_link" && %w[waiting_for_student cancelled].include?(status) }
  validates :status, inclusion: { in: STATUSES }
  validates :created_via, inclusion: { in: CREATED_VIA }
  validates :court_booker, inclusion: { in: COURT_BOOKERS }, allow_nil: true
  validates :rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :weather_step_minutes, inclusion: { in: WeatherReport::STEPS }
  # Credit reserved for the lesson, in minutes (60 = 1 credit); the card pays the rest of the price.
  # Credits::Settle keeps it equal to what the lesson's uses take from the payer's credit.
  validates :reserved_credit_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  # A series lesson knows which week of its series it is (the week's usual start).
  validates :series_usual_starts_at, presence: true, if: :recurring_series_id?
  validate :ends_after_start

  # A lesson that is booked, moved, finished, cancelled or declined takes, keeps or gives back its
  # credit (Credits::Settle).
  after_save :settle_credit, if: -> { saved_change_to_status? || saved_change_to_starts_at? || saved_change_to_ends_at? }

  scope :upcoming, -> { where(status: OPEN_STATUSES).where("starts_at > ?", Time.current) }
  scope :completed, -> { where(status: "completed") }
  scope :cancelled_or_declined, -> { where(status: %w[cancelled declined]) }
  scope :waiting_for_coach, -> { where(status: "waiting_for_coach") }
  # Lessons that start at or after `from` and before `to`.
  scope :between, ->(from, to) { where(starts_at: from...to) }

  # Moves the lesson to the times the caller gives (the length is the caller's call).
  # original_starts_at is set only the first time; every move is counted. A series lesson keeps its
  # series_usual_starts_at (the week it belongs to). The row is locked and
  # read again first, so two moves at once cannot both start from the same old time.
  def move_to!(new_starts_at, new_ends_at)
    with_lock do
      update!(starts_at: new_starts_at,
              ends_at: new_ends_at,
              original_starts_at: original_starts_at || starts_at,
              times_rescheduled: times_rescheduled + 1)
    end
  end

  # When the student's cancellation window closes: cancelling after it is late (CancellationWindow).
  def cancellation_window_closes_at = cancellation_window_closes_before(starts_at)

  # When the coach must have answered a booking (spec, "Booking a lesson"): 1 hour before the
  # start, or by the start for a booking made less than 1 hour before it.
  def answer_by
    self.class.answer_by_for(starts_at, asked_at: created_at)
  end

  # The answer deadline for a request made at asked_at for a time starting at starts_at.
  def self.answer_by_for(starts_at, asked_at:)
    asked_at > starts_at - 1.hour ? starts_at : starts_at - 1.hour
  end

  # What the lesson costs: the hourly rate (rate_cents is a snapshot of it) for the lesson's length,
  # in whole cents, half a cent rounded up. 60 min -> rate, 90 min -> 1.5 x rate.
  def price_cents
    self.class.price_cents_for(rate_cents, duration_minutes)
  end

  # The lesson's length in whole minutes.
  def duration_minutes
    ((ends_at - starts_at) / 60).round
  end

  def self.price_cents_for(rate_cents, minutes)
    (rate_cents * minutes + 30) / 60
  end

  private

  def settle_credit = Credits::Settle.new(self, now: Time.current).call

  def ends_after_start
    return if starts_at.blank? || ends_at.blank?
    errors.add(:ends_at, "must be after the start") unless ends_at > starts_at
  end
end
