# One entry of the dispute log (spec, "Weather reports, coach no-show and contests", Joshua, 10 and
# 11 Dec 2026): a student's family or the coach disagrees about a lesson (side, opened_by, reason),
# the other side can answer once (replied_by, reply), and HiCoach's staff decide (decided_by,
# outcome, and decision: what they tell both sides). A lesson has one at most, and the decision ends
# it. While it is open the coach's pay for the lesson stays pending (Coach::Wallet).
# It can be about one student's place in a group class instead, by the same rules (Joshua, 9 Dec 2026: "everything
# else should just follow the same rules as a normal lesson"): the student reported that the coach didn't show up, and
# one of them disagrees with how that was answered. What staff decide moves the money of that place alone.
#
# Side "hicoach": nobody disagreed in time, and staff gave the money back later, which HiCoach pays (hicoach_pays?;
# Disagreements::LateGiveBack). It is decided from the start.
class Disagreement < ApplicationRecord
  SIDES = %w[student coach].freeze
  HICOACH = "hicoach".freeze
  # - unchanged: the lesson and its charge stay as they are.
  # - refunded: for the student. refunded_minutes of the lesson went back, as refunded_cents to the
  #   card and refunded_credit_minutes of new credit, or it isn't owed any more. Credit given back for
  #   it before and not used, credit_taken_back_minutes, is gone (Disagreements::GiveBack). With a coach who has left,
  #   credit bought in a package goes back as money too: it is part of refunded_cents, and card_refunds says how much.
  # by_hand_cents: what had gone back to the card at Airwallex before the decision, without HiCoach.
  # by_hand_coach_cents: how much of that came off the coach, as staff said (M177): 0 when HiCoach pays it, nil when they
  #   weren't asked.
  # by_hand_refund_ids: Airwallex's ids of those refunds.
  # made_up_cents: what HiCoach then paid the coach because staff had sent back too much, with made_up_reason
  # (Disagreements::MakeUp).
  # - charged: for the coach. A lesson cancelled because the coach didn't show up went ahead after
  #   all, and is charged (Disagreements::ChargeAfterAll).
  OUTCOMES = %w[unchanged refunded charged].freeze
  MAX_LENGTH = 1000

  include ForLessonOrClass

  belongs_to :opened_by, class_name: "User"
  belongs_to :replied_by, class_name: "User", optional: true
  belongs_to :decided_by, class_name: "User", optional: true
  # What went back of the packages the lesson's credit was bought in. What the lesson's own card payment gave back is with it.
  has_many :card_refunds, dependent: :nullify
  belongs_to :made_up_by, class_name: "User", optional: true
  # What each side added to show what happened, in the order it was sent.
  has_many :files, -> { order(:attached_at, :created_at, :id) }, class_name: "DisagreementFile", dependent: :destroy,
                                                                 inverse_of: :disagreement

  validates :side, inclusion: { in: [ *SIDES, HICOACH ] }
  validates :opened_at, presence: true
  validates :reason, presence: true, length: { maximum: MAX_LENGTH }
  validates :reply, :decision, length: { maximum: MAX_LENGTH }
  validates :outcome, inclusion: { in: OUTCOMES }, allow_nil: true
  validates :lesson_id, :group_class_place_id, uniqueness: true, allow_nil: true
  validate :for_one_thing

  scope :undecided, -> { where(decided_at: nil) }
  scope :of_coach, lambda { |coach|
    left_joins(:lesson, group_class_place: :group_class)
      .where("lessons.coach_profile_id = :id OR group_classes.coach_profile_id = :id", id: coach.id)
  }
  # Those the coach is asked for their side of.
  scope :for_coach_to_answer, -> { undecided.where(side: "student", replied_at: nil) }

  def decided? = decided_at.present?
  def refunded? = outcome == "refunded"
  def hicoach_pays? = side == HICOACH
  def charged? = outcome == "charged"

  # The refunds of what was given back.
  # shortcut: a month's refund isn't tied to its class, so this is any of that parent's months in the class since the decision; tie them if months return.
  def refunds
    month = group_class_place.paid_month_share&.class_month if group_class_place&.monthly
    return subject.card_payments.flat_map(&:earned_refunds).reject(&:over_class_cost?) unless month

    CardRefund.where(class_month: ClassMonth.where(month.slice(:group_class_series_id, :learner_id, :payer_id)), created_at: decided_at..).order(:created_at)
  end

  # The one that didn't go through, or was held because the payer's bank has the payment (Payments::Chargeback.why_no_refund);
  # nil when it did or is on its way.
  def failed_refund = refunds.find(&:failed?)

  # Whether this side ("student" or "coach") can still send theirs.
  def waits_for?(asked) = !decided? && replied_at.nil? && side != asked

  # Whether this side has sent its words.
  def written_by?(asked) = side == asked || replied_at.present?

  # What both sides have sent so far: it changes with the other side's answer and with each file (Disagreements::Decide).
  def sent = [ replied_at.to_i, files.size ].join("-")
end
