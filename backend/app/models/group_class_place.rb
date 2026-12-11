# One student's place in a group class: who learns and who pays (a parent takes a place for each
# child who joins). Each student confirms separately (spec, "Group classes").
#
# - confirmed: they have the place.
# - paying: they asked to join a class within 6 days and their card isn't held yet, for example
#   because their bank wants to approve it (GroupClasses::Join). It doesn't take up space.
# - cancelled: given up, or never had; cancelled_reason "card" when it was given up because the
#   payment couldn't be held (GroupClasses::PlaceLost). cancelled_at is empty for one never had.
class GroupClassPlace < ApplicationRecord
  include WritesToCalendar

  STATUSES = %w[confirmed paying cancelled].freeze
  CANCEL_REASONS = %w[card].freeze

  belongs_to :group_class
  belongs_to :learner
  belongs_to :payer, class_name: "User"
  has_many :card_payments, dependent: :destroy
  has_many :coach_earnings, dependent: :nullify
  has_one :unpaid_charge, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :cancelled_reason, inclusion: { in: CANCEL_REASONS }, allow_nil: true
  validates :learner_id, uniqueness: { scope: :group_class_id }

  scope :confirmed, -> { where(status: "confirmed") }
  scope :paying, -> { where(status: "paying") }

  # The money for it is held on the payer's card.
  def held? = card_payments.exists?(status: "held")

  # The class's history (LessonEvent): a student joined, or left.
  after_create { record_step("joined") if status == "confirmed" }
  after_update do
    before, after = saved_change_to_status
    if after == "confirmed" then record_step("joined")
    elsif before == "confirmed" then record_step("left")
    end
  end
  before_save { self.cancelled_reason = nil unless status == "cancelled" }

  private

  # HiCoach, not the payer, gives up a place whose payment couldn't be held.
  def record_step(kind)
    LessonEvent.record!(group_class, kind, user: (payer unless cancelled_reason == "card"),
                                           data: { learner: learner_id, reason: cancelled_reason }.compact)
  end
end
