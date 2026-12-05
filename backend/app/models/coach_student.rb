class CoachStudent < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :payer, class_name: "User"
  belongs_to :learner

  validates :joined_on, presence: true
  validates :learner_id, uniqueness: { scope: [ :coach_profile_id, :payer_id ] }
end
