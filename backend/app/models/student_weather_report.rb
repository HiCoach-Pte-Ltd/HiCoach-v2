# A student's report that weather stops a lesson (spec, "Reports and contests" and "Weather
# reports, coach no-show and contests", Joshua, 10 Dec 2026). Made before the lesson starts
# (stopped_at empty), it asks for a weather cancellation; during the lesson, it says when weather
# stopped play. The coach agrees or says no until an hour after the lesson's end; a report still
# waiting then is accepted (Weather::AnswerStudentReport). Accepted, it becomes the lesson's
# weather cancellation or its WeatherReport, which give the credit.
#
# In a group class a student reports it for their own place, by the same rules, and the coach's yes stops it for
# everybody, as when the coach reports the weather (GroupClasses::WeatherStop; Decided, Joshua, M130). One report on
# a class waits at a time (GroupClass#waiting_weather_report). One made before the class that the coach never answers isn't
# accepted: HiCoach's staff ask the coach, and nobody is charged until they mark the answer (Weather::AskTheCoach).
#
# Statuses: waiting; accepted (answered_by empty when no answer came); declined (the coach said no);
# closed (the lesson was moved or cancelled another way first, or the coach didn't show up for the class, so the report
# changes nothing; after a move rain can be reported again for the new time).
class StudentWeatherReport < ApplicationRecord
  STATUSES = %w[waiting accepted declined closed].freeze
  # The coach can answer until this long after the lesson's end (Joshua, 10 Dec 2026).
  ANSWER_HOURS = 1
  # A report on a lesson cancelled another way has nothing left to answer; it closes by itself.
  ANSWERABLE_LESSON_STATUSES = %w[confirmed completed].freeze

  include ForLessonOrClass

  belongs_to :reported_by, class_name: "User"
  belongs_to :answered_by, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :reported_at, presence: true
  validates :lesson_id, :group_class_place_id, uniqueness: true, allow_nil: true
  validate :for_one_thing

  scope :waiting, -> { where(status: "waiting") }
  # Those the coach is asked to answer.
  scope :answerable, lambda {
    waiting.left_joins(:lesson, group_class_place: :group_class)
           .where("lessons.status IN (?) OR (group_class_places.status = 'confirmed' AND group_classes.status = 'open')", ANSWERABLE_LESSON_STATUSES)
  }

  def waiting? = status == "waiting"
  def answerable? = waiting? && going?

  # Whether what it is about is still on: the lesson, or the place in a class that isn't cancelled.
  def going?
    return ANSWERABLE_LESSON_STATUSES.include?(lesson.status) if lesson

    group_class_place.status == "confirmed" && occasion.status == "open"
  end

  # Nobody pays for a class the coach missed, so the weather wasn't asked about any more (NoShows::Answer).
  def closed_by_no_show? = status == "closed" && going? && group_class_place.present? && occasion.missed_by_coach?

  # Made before the lesson started: it asks for a weather cancellation.
  def before_start? = stopped_at.nil?

  # Whether the coach's silence goes to HiCoach's staff, in place of counting as a yes: the class may have been played in full.
  def asks_staff? = group_class_place_id.present? && before_start?

  # Until when the coach can answer.
  def answer_by = occasion.ends_at + ANSWER_HOURS.hours
end
