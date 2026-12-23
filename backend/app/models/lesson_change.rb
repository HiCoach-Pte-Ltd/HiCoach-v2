# A change HiCoach's staff made to an upcoming lesson (Admin::ChangeLesson). was and became hold the
# lesson's starts_at, ends_at, location_name, location_detail and surcharge_cents before and after.
class LessonChange < ApplicationRecord
  belongs_to :lesson
  belongs_to :staff, class_name: "User"

  validates :scope, inclusion: { in: Admin::ChangeLesson::SCOPES }
  validates :reason, presence: true
end
