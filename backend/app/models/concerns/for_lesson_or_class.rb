# What is for a lesson, or for one student's place in a group class: a card payment, a coach's earning, an
# unpaid charge, a report that the coach didn't show up or of the weather, a disagreement about one.
#
# A query that leaves lessons out by their payments must use for_lessons: the lesson_id of a class's
# row is null, and SQL's NOT IN finds nothing at all when its list has a null in it.
module ForLessonOrClass
  extend ActiveSupport::Concern

  included do
    belongs_to :lesson, optional: true
    belongs_to :group_class_place, optional: true

    scope :for_lessons, -> { where.not(lesson_id: nil) }
    scope :for_classes, -> { where.not(group_class_place_id: nil) }
    scope :about, ->(subject) { where((subject.is_a?(Lesson) ? :lesson : :group_class_place) => subject) }
  end

  # What a Lesson or a GroupClassPlace happens in: the lesson itself, or the place's GroupClass.
  def self.occasion(subject) = subject.is_a?(GroupClassPlace) ? subject.group_class : subject

  # What is paid for: the Lesson or the GroupClassPlace. Both have a learner and a payer.
  def subject = lesson || group_class_place

  # What happens at a time, with a coach: the Lesson or the GroupClass.
  def occasion = ForLessonOrClass.occasion(subject)

  # HiCoach's fee on this money: the lesson's or the class's own (HasFee).
  def fee = occasion.fee

  def learner = subject&.learner

  # "lesson" or "class", for a sentence.
  def noun = group_class_place_id ? "class" : "lesson"

  private

  def for_one_thing
    errors.add(:base, "is for one lesson or one place in a class") unless lesson_id.present? ^ group_class_place_id.present?
  end
end
