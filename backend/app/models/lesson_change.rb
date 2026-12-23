# A change HiCoach's staff made to an upcoming lesson (Admin::ChangeLesson). was and became hold the
# lesson's starts_at, ends_at, location_name, location_detail, surcharge_cents and card_cents (what the card pays for
# it, read by Payments::PlaceHold.came_to_need_card?) before and after.
class LessonChange < ApplicationRecord
  belongs_to :lesson
  belongs_to :staff, class_name: "User"

  validates :scope, inclusion: { in: Admin::ChangeLesson::SCOPES }
  validates :reason, presence: true
end
