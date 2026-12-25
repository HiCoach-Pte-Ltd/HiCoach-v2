# Staff's word that they gave back in Stripe, by hand, what the old app took for a lesson that ended without a charge
# (Lesson.old_app_to_give_back): how much, who and when. HiCoach can't see Stripe, and nothing here moves money. A mark
# made by mistake is undone, never deleted; at most one stands for a lesson.
class OldAppRefund < ApplicationRecord
  belongs_to :lesson
  belongs_to :given_back_by, class_name: "User"
  belongs_to :undone_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }

  scope :standing, -> { where(undone_at: nil) }

  def undone? = undone_at.present?
end
