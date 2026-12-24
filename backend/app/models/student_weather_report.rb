# A student's report that weather stops a lesson (spec, "Reports and contests" and "Weather
# reports, coach no-show and contests", Joshua, 10 Dec 2026). Made before the lesson starts
# (stopped_at empty), it asks for a weather cancellation; during the lesson, it says when weather
# stopped play. The coach agrees or says no until an hour after the lesson's end; a report still
# waiting then is accepted (Weather::AnswerStudentReport). Accepted, it becomes the lesson's
# weather cancellation or its WeatherReport, which give the credit.
#
# Statuses: waiting; accepted (answered_by empty when no answer came); declined (the coach said no);
# closed (the lesson was cancelled another way first, or moved, so the report changes nothing; after a move
# rain can be reported again for the new time).
class StudentWeatherReport < ApplicationRecord
  STATUSES = %w[waiting accepted declined closed].freeze
  # The coach can answer until this long after the lesson's end (Joshua, 10 Dec 2026).
  ANSWER_HOURS = 1
  # A report on a lesson cancelled another way has nothing left to answer; it closes by itself.
  ANSWERABLE_LESSON_STATUSES = %w[confirmed completed].freeze

  belongs_to :lesson
  belongs_to :reported_by, class_name: "User"
  belongs_to :answered_by, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :reported_at, presence: true
  validates :lesson_id, uniqueness: true

  scope :waiting, -> { where(status: "waiting") }
  # Those the coach is asked to answer.
  scope :answerable, -> { waiting.joins(:lesson).where(lessons: { status: ANSWERABLE_LESSON_STATUSES }) }

  def waiting? = status == "waiting"
  def answerable? = waiting? && ANSWERABLE_LESSON_STATUSES.include?(lesson.status)

  # Made before the lesson started: it asks for a weather cancellation.
  def before_start? = stopped_at.nil?

  # Until when the coach can answer.
  def answer_by = lesson.ends_at + ANSWER_HOURS.hours
end
