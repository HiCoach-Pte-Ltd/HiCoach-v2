# One of the times a reschedule request for one lesson offers, when it offers more than one (spec,
# "Decisions from the plan review", 7 Dec 2026). The other side picks one of them.
class RescheduleRequestTime < ApplicationRecord
  belongs_to :reschedule_request

  validates :starts_at, :ends_at, presence: true
  validates :starts_at, uniqueness: { scope: :reschedule_request_id }
  validate :ends_after_start

  private

  def ends_after_start
    return if starts_at.blank? || ends_at.blank?

    errors.add(:ends_at, "must be after the start") unless ends_at > starts_at
  end
end
