class CoachHoliday < ApplicationRecord
  belongs_to :coach_profile
  has_many :series_weeks, dependent: :nullify
  has_many :notifications, dependent: :nullify
  has_many :cancellations, dependent: :nullify

  before_validation { self.set_at ||= Time.current }

  validates :starts_on, :ends_on, presence: true
  validate :ends_on_or_after_start

  # The coach's holiday that shares any time with starts_at...ends_at, or nil. A holiday covers whole
  # Singapore days, from 00:00 on starts_on to 00:00 after ends_on, so a lesson that overlaps it at all
  # is inside it: one that runs past midnight into its first day too (spec, 7 Dec 2026).
  def self.overlapping(coach_profile_id, starts_at, ends_at)
    where(coach_profile_id: coach_profile_id)
      .where("starts_on <= ? AND ends_on >= ?", ends_at.in_time_zone.to_date, starts_at.in_time_zone.to_date)
      .order(:starts_on)
      .find { Overlap.overlaps?(_1.starts_on.in_time_zone, (_1.ends_on + 1).in_time_zone, starts_at, ends_at) }
  end

  private

  def ends_on_or_after_start
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, "must be on or after the start date") if ends_on < starts_on
  end
end
