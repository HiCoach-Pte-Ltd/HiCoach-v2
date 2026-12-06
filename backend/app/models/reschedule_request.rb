class RescheduleRequest < ApplicationRecord
  # this_lesson; until: this and the series' later lessons up to until_on, then back to the usual
  # time; all_later: this and every later lesson of the series.
  SCOPES = %w[this_lesson until all_later].freeze
  STATUSES = %w[waiting accepted declined lapsed].freeze

  belongs_to :lesson
  belongs_to :requested_by, class_name: "User"
  belongs_to :answered_by, class_name: "User", optional: true
  has_many :reschedule_request_weeks, dependent: :destroy

  validates :new_starts_at, :new_ends_at, presence: true
  validates :scope, inclusion: { in: SCOPES }
  validates :status, inclusion: { in: STATUSES }
  validate :ends_after_start
  validate :until_on_only_for_until

  # When the other side must have answered: the booking rule on the new time (1 hour before it, or
  # by it when asked less than 1 hour before it), and never after the lesson's current start.
  def answer_by
    [ Lesson.answer_by_for(new_starts_at, asked_at: created_at), lesson.starts_at ].min
  end

  private

  def ends_after_start
    return if new_starts_at.blank? || new_ends_at.blank?
    errors.add(:new_ends_at, "must be after the new start") unless new_ends_at > new_starts_at
  end

  def until_on_only_for_until
    if scope == "until"
      errors.add(:until_on, "is needed for a change until a date") if until_on.blank?
    elsif until_on.present?
      errors.add(:until_on, "is only for a change until a date")
    end
  end
end
