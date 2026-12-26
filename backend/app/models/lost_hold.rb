# A confirmed lesson that had its money held, lost the hold after its deadline
# (Payments::PlaceHold.deadline, normally 24 hours before it starts), and couldn't be held again. The
# coach chooses whether to teach it (spec, "A hold lost close to the lesson", Joshua, 11 Dec 2026).
#
# So does the coach when Airwallex still couldn't be reached for the first hold 12 hours before the lesson
# (Payments::PlaceHold.last_try): the payment then never was held.
#
# card_payment: the hold that was lost. Losing a later hold asks the coach again (Payments::AskCoach).
# Statuses: waiting; teaching (the coach teaches it anyway); called_off (the coach called it off).
class LostHold < ApplicationRecord
  STATUSES = %w[waiting teaching called_off].freeze

  belongs_to :lesson
  belongs_to :card_payment
  belongs_to :answered_by, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :lesson_id, uniqueness: true

  scope :waiting, -> { where(status: "waiting") }
  # Those the coach is asked to answer: until the lesson starts, unless the money is held again.
  scope :answerable, -> {
    waiting.joins(:lesson).where(lessons: { status: "confirmed" }).where("lessons.starts_at > ?", Time.current)
           .where.not(lesson_id: CardPayment.where(status: "held").for_lessons.select(:lesson_id))
  }

  # Those the coach called off because Airwallex couldn't be reached for the first hold in time, also when it answered since
  # and the bank wanted an approval. Not when the card was refused since.
  scope :called_off_unreached, -> { where(status: "called_off").where(card_payment: CardPayment.where(held_at: nil).where.not(status: "failed")) }

  # The hold the lesson lost after its deadline, the latest; nil when it lost none. Money taken early that is credit now,
  # because the lesson came to cost more (Payments::TakenEarly), is one too. Not another login's, from a lesson link.
  def self.payment_for(lesson)
    lesson.card_payments.where(status: %w[released credited], payer_id: lesson.payer_id, settled_at: Payments::PlaceHold.deadline(lesson)..)
          .where.not(held_at: nil).order(:settled_at).last || never_held(lesson)
  end

  # The payment the coach was asked about because Airwallex couldn't be reached. Nil once the lesson was moved to a later time.
  def self.never_held(lesson)
    record = lesson.lost_hold
    record.card_payment if record && record.card_payment.held_at.nil? && record.updated_at >= Payments::PlaceHold.deadline(lesson)
  end
  private_class_method :never_held

  # Airwallex hasn't answered yet, so nothing is wrong with the card.
  def out_of_reach? = card_payment.held_at.nil? && card_payment.status == "starting"

  def waiting? = status == "waiting"

  # What the one who pays can do, and what happens if they don't.
  def next_step(coach_first_name)
    if waiting? then "Fix it now: until it's held, #{coach_first_name} can call the lesson off."
    else "#{coach_first_name} is still teaching it. Fix it now, or your card is tried again when the lesson ends."
    end
  end

  # The lesson is still to come and still has no money held.
  def unresolved?(now)
    lesson.status == "confirmed" && lesson.starts_at > now && lesson.card_payments.none?(&:held?)
  end
end
