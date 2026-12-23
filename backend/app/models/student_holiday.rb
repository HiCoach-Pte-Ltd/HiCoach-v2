class StudentHoliday < ApplicationRecord
  include WholeDays

  belongs_to :learner
  belongs_to :set_by, class_name: "User"
  belongs_to :coach_profile, optional: true # present when a coach set the holiday
  # A lesson that stays cancelled when the holiday is removed keeps its cancellation.
  has_many :cancellations, dependent: :nullify

  validates :starts_on, :ends_on, presence: true
  validate :ends_on_or_after_start

  def set_by_coach?
    coach_profile_id.present?
  end

  private

  def ends_on_or_after_start
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, "must be on or after the start date") if ends_on < starts_on
  end
end
