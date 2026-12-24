# A student's dispute of a card charge with their bank, as Airwallex reports it (spec,
# "Chargebacks"). One row for each dispute at Airwallex; Payments::Chargeback keeps it up to date
# and makes the coach's wallet match it.
#
# - stage: how far the bank has taken it. RFI (the bank only asks for information), PRE_CHARGEBACK,
#   CHARGEBACK (the bank has taken the money back), PRE_ARBITRATION, ARBITRATION.
# - status: REQUIRES_RESPONSE, CHALLENGED (HiCoach has answered), ACCEPTED, PENDING_CLOSURE,
#   PENDING_DECISION, EXPIRED, WON, LOST, REVERSED (the bank dropped it).
# - amount_cents: what is disputed, never more than was charged.
# - respond_by: when Airwallex needs HiCoach's answer.
# - taken_at: since when the bank has the money (money_taken?), as far as HiCoach was told. Empty when it hasn't.
# - refunded_cents: what HiCoach refunded in Airwallex's web app for an enquiry (RFI) it accepted, once staff recorded it
#   (refund_recorded_by, refund_recorded_at, and Airwallex's ids of them, recorded_refund_ids; Payments::Chargeback#record_refund). The student keeps it whatever the bank does next.
# - recorded_refunds: when each of those was recorded, and how much it was (refunds_recorded).
# - enquired_cents: what the bank asked about when HiCoach accepted its enquiry; 0 for any other dispute.
# - taken_before_ids: the payment's other disputes (airwallex_id) with which the bank had money already when this one came.
# - no_refund_at, no_refund_by: staff said that no refund is made for it, so a removed coach's payout needn't wait.
# - ended_by, ended_at, ended_note, ended_as: staff ended an enquiry Airwallex never says the end of, what they checked, and
#   the stage and status it had then (Payments::Chargeback.end_enquiry!). When the bank goes on after all, it is open again.
#
# It is of a lesson's or class place's card payment, or of a package purchase (spec, "Chargebacks",
# Joshua, 21 Dec 2026; Packages::Chargeback). While the bank has a package's money the dispute holds
# what it took: credit_minutes of the package's unused credit, worth credit_cents to the coach. A lesson's holds the
# credit_minutes that had been given back for the lesson (Payments::CreditGivenBack). Or it is of the one
# payment that took a month of a weekly class (ClassMonth): that is only recorded, and staff settle it by hand.
class CardDispute < ApplicationRecord
  # From these stages on the bank has the money, until the dispute is won or dropped.
  TAKEN_STAGES = %w[CHARGEBACK PRE_ARBITRATION ARBITRATION].freeze
  RETURNED_STATUSES = %w[WON REVERSED].freeze
  # Given up before the bank took the money: it is refunded.
  CONCEDED_STATUSES = %w[ACCEPTED LOST].freeze
  ENDED_STATUSES = (RETURNED_STATUSES + CONCEDED_STATUSES).freeze

  belongs_to :card_payment, optional: true
  belongs_to :package_purchase, optional: true
  belongs_to :class_month, optional: true
  belongs_to :refund_recorded_by, class_name: "User", optional: true
  belongs_to :no_refund_by, class_name: "User", optional: true
  belongs_to :ended_by, class_name: "User", optional: true
  has_one :lesson, through: :card_payment
  has_many :coach_earnings, dependent: :nullify

  validates :airwallex_id, :stage, :status, :opened_at, presence: true
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validate { errors.add(:base, "is of one payment") unless [ card_payment_id, package_purchase_id, class_month_id ].one?(&:present?) }

  before_save { self.taken_at = (taken_at || Time.current if money_taken?) }

  # Each time the bank took the money or gave it back, for the month's figures.
  after_save { MoneyMove.keep(self) }

  # The same as over?, for queries.
  scope :over, -> { where(status: ENDED_STATUSES).or(where(status: "EXPIRED", stage: TAKEN_STAGES)).or(where("card_disputes.ended_as = card_disputes.stage || ' ' || card_disputes.status")) }
  scope :still_open, -> { where.not(id: over.select(:id)) }
  # Those whose coach_profile is this coach.
  scope :of_coach, ->(coach) {
    left_joins(:package_purchase, card_payment: [ :lesson, { group_class_place: :group_class } ], class_month: :group_class_series)
      .where("COALESCE(lessons.coach_profile_id, group_classes.coach_profile_id, package_purchases.coach_profile_id, group_class_series.coach_profile_id) = ?", coach.id)
  }
  scope :needing_answer, -> { where(status: "REQUIRES_RESPONSE") }

  def keep_money_lines(**)
    MoneyMove.follow(self, "disputed", money_taken? ? amount_cents : 0)
    MoneyMove.follow(self, "recorded", refunded_cents)
    MoneyMove.follow(self, "disputed_credit", credit_cents) if package_purchase && !package_purchase.upfront?
  end

  # Whether the student's bank has the money now, so it is off the coach's wallet.
  def money_taken?
    return false if RETURNED_STATUSES.include?(status)

    TAKEN_STAGES.include?(stage) || (stage == "PRE_CHARGEBACK" && CONCEDED_STATUSES.include?(status))
  end

  # An enquiry HiCoach accepted, whose refund is made in Airwallex's web app.
  # It stays one when the bank goes on and takes the money after all (enquiry_accepted).
  def accepted_enquiry? = enquiry_accepted? || (stage == "RFI" && status == "ACCEPTED")

  # Whether staff can record that refund: of a lesson or class place, until all of the disputed amount is back. Not of money
  # taken early for a lesson that didn't go ahead ("credited"): the coach earned nothing from it.
  # shortcut: a package or a month of a weekly class is settled by hand; do a package when an enquiry about one is accepted.
  def refund_to_record? = card_payment_id.present? && accepted_enquiry? && refunded_cents < amount_cents && card_payment.status != "credited" && !card_payment.paid_for_nothing?

  # Whether a removed coach's last payout waits for it (Coach::RemovedPayout): not once the bank has the money for good,
  # which is off the wallet, or staff said that there is no refund.
  def refund_awaited? = refund_to_record? && !no_refund_said? && !(over? && money_taken?)

  # Said before the coach was removed, it is asked again: once the last payout has left, nothing can come off the coach.
  def no_refund_said? = no_refund_at.present? && !coach_profile.removed_at&.after?(no_refund_at)

  # Those over, or going on, whose refund staff can record now and haven't: they still wait for staff (StaffWork). Recording
  # one, or saying that none was made, ends it.
  def self.refund_waiting
    where.not(card_payment_id: nil).where(refund_recorded_at: nil).where.not(status: "REQUIRES_RESPONSE")
         .where("enquiry_accepted OR (stage = 'RFI' AND card_disputes.status = 'ACCEPTED')").includes(card_payment: [ :lesson, :group_class_place ])
         .select { _1.refund_awaited? && Payments::Chargeback.not_yet(_1).nil? }
  end

  # What of refunded_cents was off the coach already, for a refund of HiCoach's own that failed and that it stands in for
  # (stood_in_cents, set as staff record it). Nothing any more once that one turns out to have gone through.
  def stands_in_cents = stood_in_cents.zero? ? 0 : [ stood_in_cents, paid.earned_refunds.select(&:failed?).sum(&:amount_cents) ].min

  def newly_refunded_cents = refunded_cents - stands_in_cents

  # What was recorded, by when: [ [ time, cents ], ... ]. One from before that was kept has only the last time.
  def refunds_recorded
    kept = recorded_refunds.map { [ Time.zone.parse(_1["at"]), _1["cents"] ] }
    before = refunded_cents - kept.sum(&:last)
    before.positive? ? [ [ kept.first&.first || refund_recorded_at || opened_at, before ], *kept ] : kept
  end

  # newly_refunded_cents, by when.
  def newly_refunded
    stood_in = stands_in_cents
    refunds_recorded.map do |at, cents|
      part = [ stood_in, cents ].min
      stood_in -= part
      [ at, cents - part ]
    end
  end

  # Whether HiCoach refunded the student and the bank hasn't got the money.
  def refunded_by_hicoach? = refunded_cents.positive? && !money_taken?

  # Whether the bank gave back what it took (the dispute won or dropped), and what HiCoach refunded for this enquiry stays off the coach all the same.
  def stays_off_though_won?
    return false unless refunded_cents.positive? && off_coach?

    all = card_payment.card_disputes
    all.all?(&:over?) && all.none?(&:money_taken?) && all.any? { TAKEN_STAGES.include?(_1.stage) && RETURNED_STATUSES.include?(_1.status) }
  end

  # What it holds of the coach's wallet: less than the disputed amount when some of the payment had been refunded.
  def taken_cents = -coach_earnings.sum(&:amount_cents)

  # Whether it holds something of the coach's: money off their wallet, or a package's unused credit.
  def off_coach? = (package_purchase_id.present? && credit_minutes.positive?) || coach_earnings.sum(:amount_cents).negative?

  def needs_answer? = status == "REQUIRES_RESPONSE"

  # An enquiry (RFI, PRE_CHARGEBACK) nobody answered in time isn't over: Airwallex says the bank will most probably go on
  # and take the money. Staff can end one (ended_by_hand?).
  def over? = ENDED_STATUSES.include?(status) || (status == "EXPIRED" && TAKEN_STAGES.include?(stage)) || ended_by_hand?

  # Whether staff ended it and the bank has done nothing since.
  def ended_by_hand? = ended_as == state

  # The stage and status together, as ended_as keeps them.
  def state = "#{stage} #{status}"

  # Still open, though Airwallex may never say how it ends: an enquiry that was answered, or that ran out of time.
  def may_never_end? = !over? && (status == "EXPIRED" || (stage == "RFI" && status == "CHALLENGED"))

  # Won, or dropped by the bank: the money is HiCoach's again.
  def returned? = RETURNED_STATUSES.include?(status)

  # Of a payment that never became a package or a paid month: the money goes back to the card (Packages::Buy.send_back,
  # GroupClasses::PayMonth.after_failing), and nothing of it was ever the coach's.
  def nothing_bought? = !card_payment && !paid.paid?

  # Whether there is a page of evidence for it (Admin::DisputeEvidence): not for a month, or when nothing was bought.
  def evidence? = !class_month && !nothing_bought?

  # Whether the payment can't be given back or charged again beside it: the bank has the money, or may still take it.
  def with_bank? = money_taken? || !over?

  # What it is of, who paid it, the coach they paid, and the student it was for (nil for a package).
  def paid = card_payment || package_purchase || class_month
  def payer = paid.payer
  def coach_profile = card_payment ? card_payment.occasion.coach_profile : paid.coach_profile
  def learner = (card_payment || class_month)&.learner

  # Where it stands, in words, for HiCoach's staff.
  def standing
    case status
    when "REQUIRES_RESPONSE" then stage == "RFI" ? "The bank is asking for information" : "Needs HiCoach's answer"
    when "CHALLENGED" then ended_by_hand? ? "Answered" : "Answered, waiting for the bank"
    when "PENDING_CLOSURE" then "Airwallex is reviewing it"
    when "PENDING_DECISION" then "The card network is deciding"
    # shortcut: Airwallex's pages differ on whether accepting an enquiry (RFI) refunds the student by itself, so staff look; say which once it is tried.
    when "ACCEPTED"
      if stage != "RFI" then "Accepted: the student keeps the money"
      elsif refunded_cents.positive? then "Accepted: #{Copy.money(refunded_cents)} was refunded at Airwallex"
      else "Accepted: check at Airwallex that the student was refunded"
      end
    when "LOST" then "Lost: the student keeps the money"
    when "WON" then "Won: the money is back"
    when "REVERSED" then "Dropped by the bank"
    when "EXPIRED" then "Not answered in time"
    else status.to_s.humanize
    end
  end
end
