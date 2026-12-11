# A student's report that the coach didn't show up (spec, "Weather reports, coach no-show and
# contests", Joshua, 10 Dec 2026). The coach agrees, or says the lesson went ahead, until the end of
# the lesson's day; a report still waiting then is settled for the student (NoShows::Answer). While
# it waits the lesson isn't charged (CardChargesJob). Accepted, the lesson is cancelled with the
# reason coach_no_show, which charges nothing.
#
# Statuses: waiting; accepted (answered_by empty when no answer came); declined (the coach was there);
# withdrawn (the student took it back, and can report again); closed (the lesson was cancelled
# another way first, so the report changes nothing).
class NoShowReport < ApplicationRecord
  STATUSES = %w[waiting accepted declined withdrawn closed].freeze
  # The coach always has this long after the lesson's end, for one that ends near midnight.
  ANSWER_HOURS = 1

  belongs_to :lesson
  belongs_to :reported_by, class_name: "User"
  belongs_to :answered_by, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :reported_at, presence: true
  validates :lesson_id, uniqueness: true

  scope :waiting, -> { where(status: "waiting") }
  # Those the coach is asked to answer.
  scope :answerable, -> { waiting.joins(:lesson).where(lessons: { status: "confirmed" }) }

  def waiting? = status == "waiting"
  def answerable? = waiting? && lesson.status == "confirmed"

  # Until when the coach can answer: the midnight that ends the day the lesson started on.
  def answer_by
    [ lesson.starts_at.in_time_zone.to_date.next_day.in_time_zone, lesson.ends_at + ANSWER_HOURS.hours ].max
  end

  # "midnight", or "12:45 am" for a lesson that ends near it.
  def answer_by_words
    time = answer_by.in_time_zone
    time == time.beginning_of_day ? "midnight" : Copy.time(time)
  end
end
