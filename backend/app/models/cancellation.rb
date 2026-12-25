class Cancellation < ApplicationRecord
  # account_switched_off: HiCoach cancelled it because the account of the payer, the learner or the
  # coach was switched off (SwitchedOff). Never charged, no penalty point, and not a failed hold.
  REASONS = %w[
    student coach weather coach_no_show no_answer_from_coach no_answer_from_student
    failed_hold series_cancelled student_holiday coach_holiday another_booking_accepted week_skipped
    request_withdrawn link_declined account_switched_off
  ].freeze
  # Why, when the coach cancels because the student asked or because they can't make it themselves
  # (Lessons::CancelByCoach): optional, one of these (Copy.cancel_detail words them).
  DETAILS = %w[cant_make_it family_emergency unwell].freeze
  # The detail of failed_hold: Airwallex couldn't be reached to hold the money (Payments::OutOfReach), so it wasn't the
  # card's fault.
  OUT_OF_REACH = "out_of_reach".freeze
  # The same two, when the bank asked the payer to approve the payment and they hadn't by the deadline.
  NOT_APPROVED = "not_approved".freeze
  # The same, when they couldn't approve it as their time ended, because staff had stopped the cards (PlaceHold.approval_shut?).
  APPROVAL_SHUT = "approval_shut".freeze
  UNAPPROVED = [ NOT_APPROVED, APPROVAL_SHUT ].freeze

  belongs_to :lesson
  belongs_to :cancelled_by, class_name: "User", optional: true
  belongs_to :coach_holiday, optional: true
  belongs_to :student_holiday, optional: true
  belongs_to :waived_by, class_name: "User", optional: true
  # The import's row for the lesson, when it came from the old app.
  has_many :moves, -> { where(v2_table: "lessons") }, class_name: "V1Import", foreign_key: :v2_id, primary_key: :lesson_id, inverse_of: false

  before_validation { self.cancelled_at ||= Time.current }
  # The lesson's history (LessonEvent): cancelled, or expired, taken or withdrawn.
  after_create do
    LessonEvent.record!(lesson, LessonEvent::CANCELLATION_KINDS.fetch(reason, "cancelled"), at: cancelled_at, user: cancelled_by,
                                                                                            data: { reason: reason, detail: detail }.compact)
  end

  # Cancelled in the old app, before the lesson moved here. What became of its money is only known there, so nobody is
  # told that nothing is charged: it may have been paid back, or still be owed (Coach::LostLessons.over_in_v1_ids is the
  # same for a list).
  def in_old_app? = moves.any? { _1.created_at >= cancelled_at }

  def out_of_reach? = detail == OUT_OF_REACH
  # Whatever the reason, approval_shut? included.
  def not_approved? = UNAPPROVED.include?(detail)
  def approval_shut? = detail == APPROVAL_SHUT

  # The coach's reason, as the lesson's page and its notice give it: what they picked, then what they wrote.
  def coach_why = [ Copy.cancel_detail("coach", detail), note.presence ].compact.join(". ").presence

  # An open chat with the lesson's card then says it was cancelled.
  # shortcut: not for a weekly lesson's card, which would hear it once for each week; tell it from
  # Lessons::CancelByCoach and CancelByStudent if coaches miss it.
  after_create { Chat::Live.card(lesson.lesson_link) if lesson.lesson_link }

  validates :reason, inclusion: { in: REASONS }
  validates :inside_window, inclusion: { in: [ true, false ] }
  validates :lesson_id, uniqueness: true
  validates :detail, inclusion: { in: [ *DETAILS, OUT_OF_REACH, *UNAPPROVED ] }, allow_nil: true
  # Credit a waiver gave back, in minutes (60 = 1 credit).
  validates :waived_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  include Waivable

  # A weather cancellation and a waiver add credit to what the payer has (Credits::Settle).
  after_save { Credits::Settle.new(lesson, now: Time.current).call }

  # Charged: a weather cancellation, and a student's cancellation inside the window (their own, the
  # coach cancelling because the student asked, or a coach-set student holiday). Before the window, and
  # for a free lesson, the lesson is cancelled free. A coach waiver does not undo the charge: the coach
  # keeps the money.
  def charged?
    Cancellations::Rules.charged?(reason: reason, inside_window: inside_window, free: Cancellations::Rules.free?(lesson))
  end

  # A late cancellation: the student's own cancellation (or a coach-set student holiday), charged
  # because it came inside the window. A weather cancellation is charged but is not late.
  def late?
    inside_window && %w[student student_holiday].include?(reason)
  end

  # The credit the rules give back before any waiver (Waivable); none once HiCoach decided what goes back.
  def rules_credit_back_minutes
    return 0 if lesson.refunded_by_hicoach?

    Cancellations::Rules.credit_back_minutes(reason: reason, lesson_minutes: lesson.duration_minutes,
                                             free: Cancellations::Rules.free?(lesson))
  end

  # Only a charged cancellation can be waived.
  def waivable_max_minutes
    charged? ? super : 0
  end
end
