class RescheduleRequest < ApplicationRecord
  # this_lesson; until: this and the series' later lessons up to until_on, then back to the usual
  # time; all_later: this and every later lesson of the series.
  SCOPES = %w[this_lesson until all_later].freeze
  # withdrawn: closed before it was answered, with nobody having missed it: the student took their own
  # request back (Reschedules::TakeBack), an account was switched off (SwitchedOff::Close), or staff changed the
  # lesson's time or length (Admin::ChangeLesson).
  STATUSES = %w[waiting accepted declined lapsed withdrawn].freeze

  belongs_to :lesson
  belongs_to :requested_by, class_name: "User"
  belongs_to :answered_by, class_name: "User", optional: true
  has_many :reschedule_request_weeks, dependent: :destroy
  # The times it offers when there are several (one lesson only); none when it offers one.
  has_many :reschedule_request_times, -> { order(:starts_at) }, dependent: :destroy, inverse_of: :reschedule_request

  # One time a request offers.
  OfferedTime = Struct.new(:starts_at, :ends_at)

  validates :new_starts_at, :new_ends_at, presence: true
  validates :scope, inclusion: { in: SCOPES }
  validates :status, inclusion: { in: STATUSES }
  validate :ends_after_start
  validate :until_on_only_for_until

  # Every time it offers, earliest first. While it waits, new_starts_at and new_ends_at are the earliest
  # of several; once accepted, the one picked.
  def times
    return [ OfferedTime.new(new_starts_at, new_ends_at) ] if reschedule_request_times.empty?

    reschedule_request_times.map { OfferedTime.new(_1.starts_at, _1.ends_at) }.sort_by(&:starts_at)
  end

  def several_times? = reschedule_request_times.size > 1

  # When the other side must have answered: the latest moment any of its times can still be picked
  # (Decided 7 Dec 2026: a request offering several times lapses only when the last can't be).
  def answer_by
    times.map { answer_by_for(_1.starts_at) }.max
  end

  # Until when one time can be picked: the booking rule on that time (1 hour before it, or by it when
  # asked less than 1 hour before it), and never after the lesson's current start.
  def answer_by_for(starts_at)
    [ Lesson.answer_by_for(starts_at, asked_at: created_at), lesson.starts_at ].min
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
