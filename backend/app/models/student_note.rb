# The coach's one private note about a student, per child (Coach::StudentPage). Only the coach who
# wrote it ever sees it. An empty note is removed rather than kept blank.
class StudentNote < ApplicationRecord
  MAX_LENGTH = 2000

  belongs_to :coach_profile
  belongs_to :learner

  validates :body, presence: true, length: { maximum: MAX_LENGTH }
  validates :learner_id, uniqueness: { scope: :coach_profile_id }
end
