# A coach's penalty point: one per lesson or group class, for cancelling it (or setting a holiday
# over it) less than 24 hours before it starts. A class follows the lesson rules (spec, "Leaving
# and cancelling a class", 8 Dec 2026): one point for the class, however many students are in it.
#
# HiCoach staff can add a point (reason "added_by_staff", with a note and no lesson) and remove any
# point (spec, Decided 9 Dec 2026). A removed point stays, with who removed it, when and why; it no
# longer counts.
#
# The coach's points now (count_now): points reset 14 days after the last one, so only the points
# since the last gap of more than 14 days count, and none once 14 days have passed since the last.
# With HIDDEN_AT or more the coach is hidden from search, and shows again as soon as they have fewer
# (Decided 9 Dec 2026).
class PenaltyPoint < ApplicationRecord
  REASONS = %w[cancelled_within_24_hours holiday_within_24_hours added_by_staff].freeze
  RESET_AFTER = 14.days
  HIDDEN_AT = 5
  NOTE_MAX = 500

  belongs_to :coach_profile
  belongs_to :lesson, optional: true
  belongs_to :group_class, optional: true
  belongs_to :added_by, class_name: "User", optional: true
  belongs_to :removed_by, class_name: "User", optional: true

  scope :standing, -> { where(removed_at: nil) }

  before_validation { self.given_at ||= Time.current }

  validates :reason, inclusion: { in: REASONS }
  validates :lesson_id, :group_class_id, uniqueness: true, allow_nil: true
  validate :for_a_lesson_or_a_class
  validates :note, presence: true, if: :added_by_staff?
  # One moved from the old app has nobody (Import::V1::PastLessons), and staff can still remove it.
  validates :added_by, presence: true, if: :added_by_staff?, on: :create
  validates :note, :removed_note, length: { maximum: NOTE_MAX }
  validates :removed_by, :removed_note, presence: true, if: :removed_at

  # How many of these points count at `now` (see the class comment).
  def self.count_now(points, now)
    times = points.select { _1.removed_at.nil? && _1.given_at <= now }.map(&:given_at).sort
    return 0 if times.empty? || now - times.last > RESET_AFTER

    count = 1
    times.each_cons(2).reverse_each do |earlier, later|
      break if later - earlier > RESET_AFTER

      count += 1
    end
    count
  end

  def added_by_staff? = reason == "added_by_staff"

  def removed? = removed_at.present?

  private

  # A staff point is for no lesson; every other point is for one lesson or one class.
  def for_a_lesson_or_a_class
    if added_by_staff?
      errors.add(:base, "added by staff is for no lesson or class") if lesson_id.present? || group_class_id.present?
    elsif !(lesson_id.present? ^ group_class_id.present?)
      errors.add(:base, "is for a lesson or for a class")
    end
  end
end
