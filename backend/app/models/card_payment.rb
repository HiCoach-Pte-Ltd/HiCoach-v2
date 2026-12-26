# A hold on a student's saved card for one lesson (spec, "Charging and credits"): placed 6 days
# before the lesson, or when the student confirms a nearer one, for the part credits don't cover.
# Or for one student's place in a group class (spec, "Paying per class, the hold"): the most the
# place could cost is held, and the price for the number who came is charged.
#
# - starting: about to be asked of Airwallex, or asked with no answer yet (tried again later).
# - held: the money is set aside on the card and not taken.
# - needs_action: the bank wants the student to approve it (3-D Secure) before it holds.
# - failed: the card was declined; failure_code is Airwallex's word for why. On one still starting, Airwallex refuses the
#   card itself and staff were told (Payments::PlaceHold#tell_staff).
# - released: the hold was let go and nothing was taken; or, with a LeftOverPayment, what was taken for a place in a class
#   that was given up is about to go back (Payments::PlaceMoneyBack).
# - charged: the money was taken, charged_cents of it. On one still held, charged_cents is what a charge asked for
#   without hearing back (Payments::Charge#taken_before?).
# - credited: the money was taken early, for a lesson that didn't go ahead, and became the payer's credit,
#   which pays the coach as it is used (its PackagePurchase).
# - returned: the money, charged_cents, was taken where it was only to be held, for a place in a class that then had
#   nothing to pay, or by a charge whose answer was lost, for a lesson that was then cancelled free. It goes back to the card
#   (Payments::PlaceMoneyBack), or pays after all if it is still here (Payments::StillHere).
#
# taken_early_at: when Airwallex took the money, where it was only to hold it. Held then means that the money waits for
# the lesson, not on the card, and charged_cents is what was taken (Payments::TakenEarly).
#
# surcharge_cents: the distance charge in amount_cents, for a lesson; nil for a place in a class, and before 24 Dec 2026.
class CardPayment < ApplicationRecord
  include ForLessonOrClass

  STATUSES = %w[starting held needs_action failed released charged credited returned].freeze
  OPEN_STATUSES = %w[starting held needs_action].freeze

  belongs_to :payer, class_name: "User"
  belongs_to :payment_card
  has_many :card_disputes, dependent: :destroy
  has_many :card_refunds, -> { where.not(status: "dropped") }
  has_many :all_card_refunds, class_name: "CardRefund", dependent: :destroy
  has_one :left_over_payment, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validate :for_one_thing

  # Credit for weather waits until the lesson's money is there (Credits::AfterPayment).
  after_save { Credits::AfterPayment.follow(lesson_id) if saved_change_to_status? && %w[held charged].include?(status) }

  scope :open, -> { where(status: OPEN_STATUSES) }

  def held? = status == "held"

  # A charge asked for this money, and its answer never came: it isn't known yet whether it was taken
  # (Payments::Charge#taken_before?).
  def asked_for? = held? && !charged_cents.nil? && taken_early_at.nil?

  # The first payment this card was asked for, for this lesson or place, with nothing held yet. A payer told of that one
  # that the bank wants to approve it isn't told again when they open the approval page, which starts a payment afresh.
  # A new card, or a hold needed again after one was held, is told anew. The notice keeps this id, not the time: two
  # servers' clocks can be some seconds apart, and a notice dated before its payment was sent again and again.
  def first_asked_id
    payments = subject.card_payments
    payments.where(payment_card_id: payment_card_id, held_at: nil)
            .where(created_at: payments.where.not(held_at: nil).maximum(:created_at)..).order(:created_at, :id).pick(:id) || id
  end

  # Whether the payer was told before then that the bank wants to approve it. A card replaced after that time changes
  # nothing: what they were told about the card before it counts. One replaced sooner counts from when it was asked.
  # shortcut: someone who opened the approval page themselves in the last 5 minutes before that time, with no run of the
  # job in between to tell them, isn't seen here and gets the later time. Keep when a payment was first asked about if it matters.
  def told_before?(time)
    payments = subject.card_payments
    told = Notification.where(user: subject.payer, kind: "#{noun}_needs_approval", created_at: ...time)
    return told.exists?([ "data->>'payment_id' = ?", first_asked_id ]) if payments.exists?(id: first_asked_id, created_at: ...time)

    told = told.where(created_at: payments.maximum(:held_at)..)
    (lesson ? told.where(lesson: lesson) : told.where("data->>'place_id' = ?", group_class_place_id)).exists?
  end

  # Whether the bank had asked the payer of this lesson or place to approve its payment before now, and it still waits for
  # them. One the bank asks about only now is nobody's fault: they weren't told yet.
  def self.waited_for_approval?(subject, now:)
    last = subject.card_payments.where(payer_id: subject.payer_id).order(:created_at).last
    last.present? && last.status == "needs_action" && last.created_at < now
  end

  # Its money was taken and is in the LeftOverPayments, and the place in a class is somebody else's by now or
  # was taken again: only the record closes, so that the place can have a payment of its own, and the money goes back
  # (Payments::PlaceMoneyBack), unless the bank has it: staff settle that.
  def left_to_staff!(now:) = update!(status: "released", settled_at: now)

  # The one the money of a lesson or a place was taken with, of its payments as they are loaded: at the end, or early.
  # Money that went back is only named to the one it came from: a child's place can be the other parent's by now.
  def self.taken(subject)
    subject.card_payments.find { _1.status == "charged" } || Payments::TakenEarly.payment(subject) || subject.card_payments.find { _1.status == "returned" && _1.payer_id == subject.payer_id }
  end

  # What becomes of the money held for a lesson that costs nothing now: "The S$80 held on your card is let go.", or "was"
  # once it has been. nil when the card held nothing for it, or it isn't known that nothing was taken. when_cancelled: nil
  # before it is cancelled; a hold let go earlier than that isn't said.
  def self.let_go_line(lesson, whose:, when_cancelled: nil)
    hold = lesson.card_payments.select(&:only_held?).max_by(&:held_at)
    return if hold.nil? || (hold.status == "released" && (when_cancelled.nil? || hold.settled_at < when_cancelled))

    "The #{Copy.money(hold.amount_cents)} held on #{whose} card #{hold.held? ? 'is' : 'was'} let go."
  end

  # Held on the card, or let go since, with none of it taken as far as HiCoach knows.
  def only_held? = held_at.present? && %w[held released].include?(status) && taken_early_at.nil? && charged_cents.nil? && left_over_payment.nil?

  STILL_CHECKING = "HiCoach is still checking the payment.".freeze

  # Whether it isn't known, or not settled yet, what became of money asked for a lesson or place that is given up: the
  # bank may have let Airwallex take it (Payments::AskApprovals), or a charge's answer was lost (asked_for?), or it was
  # taken and staff still have to look at it (LeftOverPayment). Nobody then reads that nothing was charged. Read from its
  # payments as they are loaded.
  def self.still_checking?(subject) = unfinished(subject).any? { !_1.left_over_payment&.settled? }

  # The same for a lesson or place somebody calls off free, without a hold that waits for an approval nobody has opened the
  # bank's page for: no one can approve it, and it is let go, so nothing is charged. With that page open the bank can still
  # take the money after the calling off.
  def self.maybe_taken?(subject)
    unfinished(subject).any? { (_1.status != "needs_action" || _1.approval_opened_at) && !_1.left_over_payment&.settled? }
  end

  # Money was taken for it, paid for nothing, and staff have settled it since.
  def self.taken_and_settled?(subject) = unfinished(subject).any? { _1.left_over_payment&.settled? }

  # One left to staff is released (left_to_staff!), though its money was taken.
  def self.unfinished(subject)
    subject.card_payments.select do |payment|
      payment.payer_id == subject.payer_id &&
        ((payment.status == "needs_action" && payment.intent_id) || payment.asked_for? ||
          (payment.status == "released" && payment.left_over_payment && payment.paid_for_nothing?))
    end
  end
  private_class_method :unfinished

  # What was charged, less what nobody earned of it (LeftOverPayment).
  def earned_from_cents = charged_cents - (left_over_payment&.amount_cents || 0)

  # What went back of what was earned: not what nobody earned of it (LeftOverPayment), which the coach never had.
  def earned_refunds = card_refunds.none? ? [] : card_refunds.reject { _1.id == left_over_payment&.card_refund_id }

  # Money taken early left the card before the lesson or class. Not what was asked for at its end and paid only later, when
  # HiCoach decided for the coach (Payments::StillHere).
  def taken_before_it? = taken_early_at.present? && taken_early_at < (lesson || group_class_place.group_class).ends_at

  # Money that came in for a lesson or place that has nothing to pay, whatever became of it.
  def self.for_nothing(subject) = subject.card_payments.find { _1.paid_for_nothing? && _1.left_over_payment }

  # Whether this money, if Airwallex took it, has paid for nothing: it was only to be held, or was owed no more (Payments::Sync).
  # Its status doesn't say that it was taken; its LeftOverPayment does, unless HiCoach never heard.
  def paid_for_nothing? = status != "charged" && taken_early_at.nil?

  # What Airwallex took. Ask it only of a payment whose money was taken.
  def taken_cents = charged_cents || left_over_payment&.amount_cents || amount_cents

  # Whether the student's bank has this money, or may still take it. An enquiry HiCoach accepted counts: the refund is made at Airwallex.
  def with_the_bank? = card_disputes.any? { !CardDispute::RETURNED_STATUSES.include?(_1.status) }
end
