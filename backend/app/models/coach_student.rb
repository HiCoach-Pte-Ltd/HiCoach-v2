class CoachStudent < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :payer, class_name: "User"
  belongs_to :learner

  validates :joined_on, presence: true
  validates :learner_id, uniqueness: { scope: [ :coach_profile_id, :payer_id ] }

  # Whoever joins goes off the coach's Invite list: their number isn't needed there any more (InvitedStudent).
  after_create { coach_profile.invited_students.where(mobile: payer.whatsapp_number).delete_all if payer.whatsapp_number }

  # The learner and their payer are the coach's student from now on (spec, "joins the coach's Students
  # when they book or confirm their first lesson"); a pair that already joined keeps its first day.
  def self.join!(coach_profile, payer:, learner:, on:)
    find_or_create_by!(coach_profile: coach_profile, payer: payer, learner: learner) { _1.joined_on = on }
  end
end
