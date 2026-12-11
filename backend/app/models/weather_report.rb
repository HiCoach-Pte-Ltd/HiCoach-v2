# The coach's report that weather stopped a lesson (spec, "Weather"). The lesson stays confirmed and
# is charged in full; the student gets credit for the time not played, and the coach can give back
# more, up to the time played (Waivable).
class WeatherReport < ApplicationRecord
  # The whole lesson counts as played however early weather stops it (spec, 7 Dec 2026): stored as a
  # step of 0 minutes.
  WHOLE_LESSON = 0
  # The coach's choices, in the order they are offered.
  STEPS = [ 15, 20, 30, 60, WHOLE_LESSON ].freeze

  belongs_to :lesson
  belongs_to :reported_by, class_name: "User"
  belongs_to :waived_by, class_name: "User", optional: true

  validates :stopped_at, :reported_at, presence: true
  validates :step_minutes, inclusion: { in: STEPS }
  validates :played_minutes, :unplayed_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :lesson_id, uniqueness: true
  # Credit a waiver gave back, in minutes (60 = 1 credit).
  validates :waived_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :minutes_make_the_lesson

  include Waivable

  # The time not played and a waiver add credit to what the payer has (Credits::Settle).
  after_save { Credits::Settle.new(lesson, now: Time.current).call }

  # The credit the rules give back before any waiver (Waivable): the time not played. A free lesson
  # gives nothing back (spec, 7 Dec 2026), nor does one HiCoach decided what goes back for.
  def rules_credit_back_minutes
    Cancellations::Rules.free?(lesson) || lesson.refunded_by_hicoach? ? 0 : unplayed_minutes
  end

  # Nothing to waive on a free lesson.
  def waivable_max_minutes
    Cancellations::Rules.free?(lesson) ? 0 : super
  end

  private

  def minutes_make_the_lesson
    return if lesson.blank? || played_minutes.nil? || unplayed_minutes.nil?

    errors.add(:unplayed_minutes, "must make the lesson's length with the minutes played") unless played_minutes + unplayed_minutes == lesson.duration_minutes
  end
end
