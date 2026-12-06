# A series' time shifted for a period: every usual date from from_on to until_on (no until_on: for
# good) moves by offset_minutes (the new time minus the changed lesson's time; Sat 11:00 am to
# Sun 9:00 am is +1320). The series' own weekday and time never change.
class SeriesPeriod < ApplicationRecord
  belongs_to :recurring_series
  belongs_to :reschedule_request, optional: true

  validates :from_on, presence: true
  # Less than a week either way, so no week lands on another week's usual start. A shift close to a
  # week can still overlap the next week's time; Series::Extend then skips that week as taken.
  MAX_OFFSET_MINUTES = 7 * 24 * 60 - 1
  validates :offset_minutes, numericality: { only_integer: true, in: -MAX_OFFSET_MINUTES..MAX_OFFSET_MINUTES }
  validate :until_after_from

  private

  def until_after_from
    return if from_on.blank? || until_on.blank?
    errors.add(:until_on, "must be after the start date") unless until_on > from_on
  end
end
