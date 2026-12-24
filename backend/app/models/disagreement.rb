# One entry of the dispute log (spec, "Weather reports, coach no-show and contests", Joshua, 10 and
# 11 Dec 2026): a student's family or the coach disagrees about a lesson (side, opened_by, reason),
# the other side can answer once (replied_by, reply), and HiCoach's staff decide (decided_by,
# outcome, and decision: what they tell both sides). A lesson has one at most, and the decision ends
# it. While it is open the coach's pay for the lesson stays pending (Coach::Wallet).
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

  belongs_to :lesson
  belongs_to :opened_by, class_name: "User"
  belongs_to :replied_by, class_name: "User", optional: true
  belongs_to :decided_by, class_name: "User", optional: true
  belongs_to :made_up_by, class_name: "User", optional: true
  # What went back of the packages the lesson's credit was bought in. What the lesson's own card payment gave back is with it.
  has_many :card_refunds, dependent: :nullify
  # What each side added to show what happened, in the order it was sent.
  has_many :files, -> { order(:attached_at, :created_at, :id) }, class_name: "DisagreementFile", dependent: :destroy,
                                                                 inverse_of: :disagreement

  validates :side, inclusion: { in: [ *SIDES, HICOACH ] }
  validates :opened_at, presence: true
  validates :reason, presence: true, length: { maximum: MAX_LENGTH }
  validates :reply, :decision, length: { maximum: MAX_LENGTH }
  validates :outcome, inclusion: { in: OUTCOMES }, allow_nil: true
  validates :lesson_id, uniqueness: true

  scope :undecided, -> { where(decided_at: nil) }
  # Those the coach is asked for their side of.
  scope :for_coach_to_answer, -> { undecided.where(side: "student", replied_at: nil) }

  def decided? = decided_at.present?
  def refunded? = outcome == "refunded"
  def hicoach_pays? = side == HICOACH
  def charged? = outcome == "charged"

  # Whether this side ("student" or "coach") can still send theirs.
  def waits_for?(asked) = !decided? && replied_at.nil? && side != asked

  # Whether this side has sent its words.
  def written_by?(asked) = side == asked || replied_at.present?

  # What both sides have sent so far: it changes with the other side's answer and with each file (Disagreements::Decide).
  def sent = [ replied_at.to_i, files.size ].join("-")
end
