# One student's place in a group class: who learns and who pays (a parent takes a place for each
# child who joins). Each student confirms separately (spec, "Group classes").
#
# - confirmed: they have the place.
# - paying: they asked to join a class within 6 days and their card isn't held yet, for example
#   because their bank wants to approve it (GroupClasses::Join). It doesn't take up space.
# - giving: it is being given to them from the waiting list while their card is held
#   (GroupClasses::GivePlaces). It doesn't take up space either.
# - cancelled: given up, or never had; cancelled_reason "card" when it was given up because the
#   payment couldn't be held, "out_of_reach" when that was because Airwallex couldn't be reached, "not_approved" when
#   the payer hadn't approved it with their bank in time, "approval_shut" when they couldn't, because staff had stopped
#   the cards as their time ended
#   (GroupClasses::PlaceLost). cancelled_at is empty for one never had.
#
# A place given up after free cancellation ended (late?) is still paid for (GroupClasses::LateCancel):
# - late_charge_cents: what it costs, for the whole class. nil when it was given up in time.
# - still_counts: whether the coach chose that the student still counts towards the class size, which
#   sets what the others pay. nil until the coach chooses; the student counts meanwhile.
# It stays so while the place is asked for again (paying, giving), and ends only when the student is in the class.
#
# A student can have more than one row in a class, though never more than one confirmed: when a child's other parent
# asks for the place, the try has a row of its own (GroupClass#place_for), so a row never changes payer.
#
# monthly: a month the student paid before monthly payments were taken out covers it
# (GroupClasses::Monthly). It is never held or charged for, and giving it up never costs more. A
# place no paid month covers is paid for as any other.
#
# one_week: joining (paying) asked for this week of a weekly class only, because the student was booked every week
# (GroupClasses::Join). It stays so if the weekly place ends before the payment is through.
#
# free_until: a place from the waiting list can be given up free until then, however close the class is.
# free_from_notice: it can be given up free until its notice has reached the payer and for an hour after that
# (free_until is then set anew, GivePlaces.notice_reached).
class GroupClassPlace < ApplicationRecord
  include WritesToCalendar

  STATUSES = %w[confirmed paying giving cancelled].freeze
  # Given up because its payment couldn't be held: the card, Airwallex couldn't be reached to hold it, or the payer hadn't
  # approved it with their bank in time, or couldn't.
  LOST = %w[card out_of_reach not_approved approval_shut].freeze
  CANCEL_REASONS = LOST

  belongs_to :group_class
  # A lesson has these itself, so what takes either can ask it (Disagreements).
  delegate :fee, :coach_profile, :starts_at, :ends_at, to: :group_class
  belongs_to :learner
  belongs_to :payer, class_name: "User"
  has_many :card_payments, dependent: :destroy
  has_many :coach_earnings, dependent: :nullify
  has_one :unpaid_charge, dependent: :destroy
  has_one :month_share, class_name: "ClassMonthShare", dependent: :nullify
  has_one :no_show_report, dependent: :destroy
  has_one :disagreement, dependent: :destroy
  has_many :disagreement_files, dependent: :destroy
  has_one :student_weather_report, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :cancelled_reason, inclusion: { in: CANCEL_REASONS }, allow_nil: true
  validates :learner_id, uniqueness: { scope: :group_class_id, conditions: -> { confirmed } }, if: -> { status == "confirmed" }

  scope :confirmed, -> { where(status: "confirmed") }
  scope :paying, -> { where(status: "paying") }
  scope :giving, -> { where(status: "giving") }
  scope :late, -> { where.not(status: "confirmed").where.not(late_charge_cents: nil) }
  # The places that are paid for, and those that set the class size (GroupClasses::Price).
  scope :paid_for, -> { confirmed.or(late) }
  # Not those the coach didn't show up for (missed_by_coach?).
  scope :not_missed, lambda {
    reports = NoShowReport.for_classes
    missed = reports.where(status: NoShowReport::MISSED).joins(:group_class_place).select("group_class_places.group_class_id")
    where.not(group_class_id: missed).or(where(id: reports.where(status: "overruled").select(:group_class_place_id)))
  }
  # Those HiCoach decided are charged after all (charged_after_all?) once their class was settled, and that nothing has been
  # taken or is owed for yet.
  scope :to_charge_after_all, lambda {
    confirmed.where(monthly: false, id: NoShowReport.for_classes.where(status: "overruled").select(:group_class_place_id),
                    group_class_id: GroupClass.where(status: "open").where.not(settled_at: nil).select(:id))
             .where.not(id: CardPayment.for_classes.where(status: "charged").select(:group_class_place_id))
             .where.not(id: UnpaidCharge.where.not(group_class_place_id: nil).select(:group_class_place_id))
  }
  scope :counted, -> { confirmed.or(late.where(still_counts: [ true, nil ])) }

  # The money for it is held on the payer's card.
  def held? = card_payments.exists?(status: "held", payer_id: payer_id)

  # Who paid the month that covers it (monthly): not always the payer, since the other parent can take the
  # place back in a week the student gave up.
  def month_payer = paid_month_share&.class_month&.payer

  # The part of that month that is for this class.
  def paid_month_share
    ClassMonthShare.of_paid_months.includes(class_month: :payer).find_by(group_class_id: group_class_id, class_months: { learner_id: learner_id })
  end

  # The place of the student who started the class.
  def starter? = learner_id == group_class.started_by_id

  # Whether it is paid for. In a cancelled class, only the place of the student who started it and
  # cancelled it late (GroupClasses::GiveUp).
  def to_pay?
    return false if missed_by_coach?
    return late? if group_class.cancelled_reason == "starter"

    group_class.status == "open" && (status == "confirmed" || late?)
  end

  # The card was refused at the end of the class and nobody has paid the coach since, HiCoach neither.
  def owed_to_coach? = !unpaid_charge.nil? && !unpaid_charge.paid? && !unpaid_charge.covered?

  # Whether money Airwallex took for it is staff's to settle: it is owed nothing, now or when the class ends
  # (Payments::ReleaseHold, TakenEarly.keeps?). Not one that is still being joined or given: the class it is for is ahead.
  def nothing_to_pay?
    return false if unpaid_charge || (%w[paying giving].include?(status) && group_class.status == "open")

    monthly || !to_pay? || GroupClasses::Price.place_cents(self).zero?
  end

  # The coach didn't show up, by this student's report or another's, so no place in the class is paid for, one
  # cancelled late included. Only the one HiCoach decided is charged after all.
  def missed_by_coach? = group_class.missed_by_coach? && !charged_after_all?

  # HiCoach decided for the coach about a report that was accepted (Disagreements::ChargeAfterAll).
  def charged_after_all? = status == "confirmed" && (no_show_report&.overruled? || false)

  def late? = status != "confirmed" && !late_charge_cents.nil?

  # free_from_notice while the notice can still reach them: once it can't, on a phone or by email, free_until counts.
  def waits_for_notice? = free_from_notice && (Push.phones(payer).exists? || Emails.reminds?(payer))

  def counts? = status == "confirmed" || (late? && still_counts != false)

  # Who gave it up, when that isn't the payer, and whether it was for a holiday: for the history, set just before it is given up.
  attr_accessor :given_up_by, :for_holiday

  # The class's history (LessonEvent): a student joined, or left.
  after_create { record_step("joined") if status == "confirmed" }
  after_update do
    before, after = saved_change_to_status
    if after == "confirmed" then record_step("joined")
    elsif before == "confirmed" then record_step("left")
    end
  end
  # Taken again after it was given up: it is paid for anew, and what Airwallex took too early for it before goes back. One
  # given up late was still paid for, so its money pays for it now, as its hold does.
  after_update do
    if status_before_last_save == "cancelled" && saved_change_to_status?
      Payments::TakenEarly.taken_again(self, free: late_charge_cents_before_last_save.nil?)
    end
  end
  # The first on the class's waiting list gets it.
  after_update_commit { GroupClasses::WaitingList.place_opened(group_class) if saved_change_to_status? && status_before_last_save == "confirmed" }
  before_save do
    # Joined again: why it was lost, and what leaving late cost, are gone. Not while they only try to: a card that is
    # declined again leaves the place lost to the card (Page#away_line, PlaceLost#times_lost).
    self.cancelled_reason = nil if status == "confirmed"
    self.late_charge_cents = self.still_counts = nil if status == "confirmed"
    self.monthly = paid_monthly? && !charged_apart? if status == "confirmed"
  end

  private

  def paid_monthly?
    ClassMonthShare.of_paid_months.exists?(group_class_id: group_class_id, class_months: { learner_id: learner_id })
  end

  # The month's money for it went back, and HiCoach then decided that the class is paid after all: it is charged on its
  # own (Disagreements::ClassChargeAfterAll).
  def charged_apart? = charged_after_all? && !disagreement&.charge_cents.nil?

  # HiCoach, not the payer, gives up a place whose payment couldn't be held.
  def record_step(kind)
    who, holiday = given_up_by, for_holiday if kind == "left"
    LessonEvent.record!(group_class, kind, user: (who || payer unless LOST.include?(cancelled_reason)),
                                           data: { learner: learner_id, reason: cancelled_reason, holiday: holiday, late_charge_cents: late_charge_cents }.compact)
  end
end
