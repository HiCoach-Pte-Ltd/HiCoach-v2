class CoachHoliday < ApplicationRecord
  belongs_to :coach_profile
  has_many :series_weeks, dependent: :nullify
  has_many :notifications, dependent: :nullify

  before_validation { self.set_at ||= Time.current }

  validates :starts_on, :ends_on, presence: true
  validate :ends_on_or_after_start

  private

  def ends_on_or_after_start
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, "must be on or after the start date") if ends_on < starts_on
  end
end
