# A lesson or a series the coach sends as a private link (spec, "Payment links"). The address carries a
# random code and nothing personal (LinkCode: "K7QM4-XP2RD"). Once claimed, only the claiming account
# can confirm through it.
class LessonLink < ApplicationRecord
  include LinkCode

  PLACE_CHOSEN_BY = %w[coach student].freeze
  # Why an open link closed before anyone confirmed it: another booking took its time.
  CLOSED_REASONS = %w[taken].freeze

  belongs_to :coach_profile
  belongs_to :lesson, optional: true
  belongs_to :recurring_series, optional: true
  belongs_to :claimed_by, class_name: "User", optional: true

  validates :place_chosen_by, inclusion: { in: PLACE_CHOSEN_BY }
  validates :closed_reason, inclusion: { in: CLOSED_REASONS }, allow_nil: true
  validate :lesson_or_series

  def url = WebAddress.url("l/#{display_code}")

  # The lesson the link is about: the one-off lesson, or a series' first lesson.
  def first_lesson
    lesson || recurring_series&.lessons&.order(:starts_at)&.first
  end

  # What an open link covers: the lesson, or the series and its lessons still waiting for the student.
  def waiting_records
    series = recurring_series
    series ? [ series, *series.lessons.where(status: "waiting_for_student") ] : [ lesson ]
  end

  private

  def lesson_or_series
    errors.add(:base, "a link is for a lesson or a series") unless lesson_id.present? ^ recurring_series_id.present?
  end
end
