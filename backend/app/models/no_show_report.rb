# A student's report that the coach didn't show up (spec, "Weather reports, coach no-show and
# contests", Joshua, 10 Dec 2026). The coach agrees, or says the lesson went ahead, until the end of
# the lesson's day; a report still waiting then is settled for the student (NoShows::Answer). While
# it waits the lesson isn't charged (CardChargesJob). Accepted, the lesson is cancelled with the
# reason coach_no_show, which charges nothing.
#
# In a group class each student reports for their own place, by the same rules (Joshua, 9 Dec 2026). The class isn't
# cancelled: once one report is accepted, no place in it is paid for (GroupClass#missed_by_coach?).
#
# Statuses: waiting; accepted (answered_by empty when no answer came); declined (the coach was there);
# withdrawn (the student took it back, and can report again); closed (the lesson was cancelled
# another way first, so the report changes nothing); overruled (accepted, and HiCoach then decided for the coach, so
# the place is charged after all: Disagreements::ChargeAfterAll. For a class only: a lesson's cancellation is undone).
class NoShowReport < ApplicationRecord
  STATUSES = %w[waiting accepted declined withdrawn closed overruled].freeze
  # Those that mean nobody else in the class pays, also once HiCoach decided for the coach about the student who reported it.
  MISSED = %w[accepted overruled].freeze
  # The coach always has this long after the lesson's end, for one that ends near midnight.
  ANSWER_HOURS = 1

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
           .where("lessons.status = 'confirmed' OR (group_class_places.status = 'confirmed' AND group_classes.status = 'open')")
  }

  def waiting? = status == "waiting"
  def accepted? = status == "accepted"
  def overruled? = status == "overruled"
  def answerable? = waiting? && going?

  # A student's report about their own place in a class, not a parent's about a child's.
  def about_own_place? = group_class_place.present? && group_class_place.learner.user_id == reported_by_id

  # Whether what it is about is still on: a booked lesson, or a place in a class that isn't cancelled.
  def going? = subject.status == "confirmed" && (lesson.present? || occasion.status == "open")

  # Until when the coach can answer: the midnight that ends the day the lesson or class started on.
  def answer_by
    [ occasion.starts_at.in_time_zone.to_date.next_day.in_time_zone, occasion.ends_at + ANSWER_HOURS.hours ].max
  end

  # "midnight", or "Sun 13 Dec, 12:45 am" for a lesson that ends near it. The page that asks says it too, before the
  # report is made.
  def answer_by_words
    time = answer_by.in_time_zone
    time == time.beginning_of_day ? "midnight" : Copy.until_time(time, asked_at: reported_at || Time.current)
  end
end
