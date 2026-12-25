class CoachStudent < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :payer, class_name: "User"
  belongs_to :learner

  validates :joined_on, presence: true
  validates :learner_id, uniqueness: { scope: [ :coach_profile_id, :payer_id ] }

  # Whoever joins goes off the coach's Invite list: their number isn't needed there any more (InvitedStudent).
  after_create { coach_profile.invited_students.where(mobile: payer.whatsapp_number).delete_all if payer.whatsapp_number }

  # Those with a lesson or class booked. The others only bought a package (bought!): they are on the coach's list, and
  # nothing else changes for them until they book.
  scope :booked, -> { where(bought_only: false) }

  # The learner and their payer are the coach's student from now on (spec, "joins the coach's Students
  # when they book or confirm their first lesson"); a pair that already joined keeps its first day.
  # Who the lessons are for is known now, so a payer who stood on the list only for buying goes off it (bought!).
  def self.join!(coach_profile, payer:, learner:, on:)
    pair = find_or_create_by!(coach_profile: coach_profile, payer: payer, learner: learner) { _1.joined_on = on }
    pair.update!(bought_only: false, joined_on: on) if pair.bought_only
    where(coach_profile: coach_profile, payer: payer, bought_only: true).each { _1.make_way_for(learner) }
    pair
  end

  # Someone new to the coach bought a package: they are on the coach's Students list from now on, by their own name.
  # The lessons may be for a child, which the first booking tells (join!).
  def self.bought!(coach_profile, payer:, on:)
    return if exists?(coach_profile: coach_profile, payer: payer)

    learner = Learner.find_by(user: payer) || Learner.create!(user: payer, name: payer.name)
    create!(coach_profile: coach_profile, payer: payer, learner: learner, joined_on: on, bought_only: true)
  end

  # What the coach wrote about the buyer is about whoever takes their place on the list.
  def make_way_for(taking)
    notes = coach_profile.student_notes
    notes.where(learner_id: learner_id).update_all(learner_id: taking.id) unless notes.exists?(learner_id: taking.id)
    destroy!
    # A parent who only bought isn't asked about as one who has lessons (a holiday's "Who is away?"). Kept when anything
    # else names them.
    return if Children.used?(learner) || learner.student_holidays.exists?

    transaction(requires_new: true) { learner.reload.destroy! }
  rescue ActiveRecord::InvalidForeignKey
    nil
  end
end
