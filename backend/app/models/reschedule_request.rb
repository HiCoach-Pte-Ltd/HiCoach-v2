class RescheduleRequest < ApplicationRecord
  SCOPES = %w[this_lesson all_later].freeze
  STATUSES = %w[waiting accepted declined lapsed].freeze

  belongs_to :lesson
  belongs_to :requested_by, class_name: "User"

  validates :new_starts_at, :new_ends_at, presence: true
  validates :scope, inclusion: { in: SCOPES }
  validates :status, inclusion: { in: STATUSES }
  validate :ends_after_start

  private

  def ends_after_start
    return if new_starts_at.blank? || new_ends_at.blank?
    errors.add(:new_ends_at, "must be after the new start") unless new_ends_at > new_starts_at
  end
end
