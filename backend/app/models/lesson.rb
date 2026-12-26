class Lesson < ApplicationRecord
  include CancellationWindow
  include WritesToCalendar
  include AsksForClass
  include HasFee

  # class_made: the booking asked for a group class, and the coach accepted it (AsksForClass).
  STATUSES = %w[waiting_for_coach waiting_for_student confirmed completed cancelled declined class_made].freeze
  COURT_BOOKERS = %w[student coach].freeze
  # skipped_week: asked for in place of a week the weekly lesson skipped (SkippedWeeks::Ask).
  # coach_confirmed: the coach booked it as already confirmed, paid with the student's credit
  # (Lessons::BookConfirmed).
  CREATED_VIA = %w[student_booking chat_card payment_link series skipped_week coach_confirmed].freeze
  OPEN_STATUSES = %w[waiting_for_coach waiting_for_student confirmed].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :learner
  # A lesson link for a "New student" waits for the student with no payer until someone claims it, and
  # stays without one if it closes unclaimed.
  belongs_to :payer, class_name: "User", optional: true
  belongs_to :recurring_series, optional: true
  # Another time for a skipped week: the weekly lesson whose week it makes up (make_up_usual_starts_at:
  # that week's usual start). It is a lesson of its own, not a week of the weekly lesson.
  belongs_to :make_up_series, class_name: "RecurringSeries", optional: true
  # The times a booking offers when it offers several; none when it offers one (its own time).
  has_many :booking_times, -> { order(:starts_at) }, dependent: :destroy, inverse_of: :lesson
  # The place picked from Google's suggestions; nil for a place that was only typed.
  belongs_to :place, optional: true
  # The group class the booking became.
  belongs_to :group_class, optional: true
  has_one :lesson_link, dependent: :destroy
  has_many :reschedule_requests, dependent: :destroy
  # Changes HiCoach's staff made to it (Admin::ChangeLesson).
  has_many :lesson_changes, dependent: :destroy
  has_one :cancellation, dependent: :destroy
  # Before card_payments: it names the hold that was lost.
  has_one :lost_hold, dependent: :destroy
  has_many :card_payments, dependent: :destroy
  has_one :unpaid_charge, dependent: :destroy
  has_many :old_app_refunds, dependent: :destroy
  has_one :penalty_point, dependent: :destroy
  has_one :weather_report, dependent: :destroy
  has_one :student_weather_report, dependent: :destroy
  has_one :no_show_report, dependent: :destroy
  has_one :disagreement, dependent: :destroy
  has_many :disagreement_files, dependent: :destroy
  has_one :credit_refund, dependent: :destroy
  # The promo code it was booked with, which stays on it (rule 15), and the payer's use of that code.
  belongs_to :promo_code, optional: true
  has_one :promo_code_use, dependent: :destroy
  # The most one of HiCoach's codes takes off it. Empty on a lesson booked before there was a most: it has none.
  attribute :promo_most_cents, default: -> { PromoCodes::HICOACH_MOST_CENTS }
  # The credit the lesson takes, and the credit given back for it (Credits::Settle).
  has_many :credit_uses, dependent: :destroy
  has_many :credit_batches, dependent: :nullify
  # A series week keeps its record, and a notification its text, if the lesson goes.
  has_many :series_weeks, dependent: :nullify
  has_many :notifications, dependent: :nullify

  validates :starts_at, :ends_at, presence: true
  validates :payer, presence: true, unless: -> { created_via == "payment_link" && %w[waiting_for_student cancelled].include?(status) }
  validates :status, inclusion: { in: STATUSES }
  validates :created_via, inclusion: { in: CREATED_VIA }
  validates :court_booker, inclusion: { in: COURT_BOOKERS }, allow_nil: true
  validates :rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :weather_step_minutes, inclusion: { in: WeatherReport::STEPS }
  # Credit reserved for the lesson, in minutes (60 = 1 credit); the card pays the rest of the price.
  # Credits::Settle keeps it equal to what the lesson's uses take from the payer's credit.
  validates :reserved_credit_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  # A series lesson knows which week of its series it is (the week's usual start).
  validates :series_usual_starts_at, presence: true, if: :recurring_series_id?
  validate :ends_after_start

  # The lessons of weekly weeks that are back on after a holiday: the one cancelled, or the one made since.
  def self.back_on(weeks) = weeks.filter_map { _1.lesson || find_by(recurring_series: _1.series, starts_at: _1.starts_at, status: "confirmed") }

  # Finished in the old app, which gave its money back or still owed it (Import::V1::PastLessons): nobody is told here that nothing was
  # charged. Cancellation#in_old_app? is the same for a cancelled one.
  def money_unclear_in_old_app?
    paid_in_old_app.nil? && status == "completed" && V1Import.exists?(v2_table: "lessons", v2_id: id, created_at: ends_at..)
  end

  # A lesson that is booked, moved, finished, cancelled or declined takes, keeps or gives back its
  # credit (Credits::Settle).
  after_save :settle_credit, if: -> { saved_change_to_status? || saved_change_to_starts_at? || saved_change_to_ends_at? }
  # Declined, or cancelled free: the use of its promo code is given back (PromoCodes::Uses).
  after_save -> { PromoCodes::Uses.settle(self) }, if: :saved_change_to_status?
  after_save -> { PromoCodes::HicoachPays.settle(self) }, if: :saved_change_to_status?
  # Who asked for it, when that isn't the one who pays (SkippedWeeks::Ask); kept in its history.
  attr_writer :asked_by
  # Its history, for the admin panel (LessonEvent). Cancellations record their own step.
  has_many :events, -> { in_order }, class_name: "LessonEvent", dependent: :delete_all
  after_create do
    LessonEvent.record!(self, "made", at: created_at, user: maker,
                                      data: { status: status, created_via: created_via })
  end
  after_update :record_step

  scope :upcoming, -> { where(status: OPEN_STATUSES).where("starts_at > ?", Time.current) }
  scope :completed, -> { where(status: "completed") }
  scope :cancelled_or_declined, -> { where(status: %w[cancelled declined]) }
  scope :waiting_for_coach, -> { where(status: "waiting_for_coach") }
  # The old app took the money and the lesson was then cancelled free here, or declined: its money goes back, and the
  # student reads so for good (M235). Not one cancelled late or for the weather, which is charged (Cancellations::Rules), and not
  # one the old app cancelled itself (Cancellation#in_old_app?).
  scope :old_app_money_back, -> do
    free = Cancellation.where.not(id: Cancellations::Rules.chargeable).where.not(id: Cancellation.joins(:moves).where("v1_imports.created_at >= cancellations.cancelled_at"))
    paid = where(paid_in_old_app: true)
    paid.where(status: "cancelled", id: free.select(:lesson_id)).or(paid.where(status: "declined"))
  end
  # Paid for in the old app and taught here, after the move: it adds nothing to the coach's wallet.
  scope :paid_there_taught_here, -> do
    where(paid_in_old_app: true, status: %w[confirmed completed])
      .where("EXISTS (SELECT 1 FROM v1_imports WHERE v1_imports.v2_table = 'lessons' AND v1_imports.v2_id = lessons.id AND v1_imports.created_at < lessons.ends_at)")
  end
  # Those of them on staff's list, to give back in Stripe by hand and mark as given back (OldAppRefund).
  scope :old_app_to_give_back, -> { old_app_money_back.where.not(id: OldAppRefund.standing.select(:lesson_id)) }
  # Finished in the old app without its being paid (Import::V1::PastLessons). HiCoach charges nothing for them.
  scope :not_paid_in_old_app, -> { where(paid_in_old_app: false) }
  # Requests the coach has left for as long as a chat may go unanswered: the admin panel's "not answering"
  # list. A weekly lesson counts once, by its first week.
  scope :request_not_answered, ->(now) do
    asked = waiting_for_coach.where(created_at: ..(now - Conversation::NOT_ANSWERED_AFTER))
    where(id: asked.select("DISTINCT ON (COALESCE(recurring_series_id::text, 'lesson ' || lessons.id::text)) lessons.id")
                   .order(Arel.sql("COALESCE(recurring_series_id::text, 'lesson ' || lessons.id::text), starts_at")))
  end
  # Lessons that start at or after `from` and before `to`.
  scope :between, ->(from, to) { where(starts_at: from...to) }

  # Moves the lesson to the times the caller gives (the length is the caller's call).
  # original_starts_at is set only the first time; every move is counted. A series lesson keeps its
  # series_usual_starts_at (the week it belongs to). The row is locked and
  # read again first, so two moves at once cannot both start from the same old time.
  # by: whose answer or change moves it, for the lesson's history.
  def move_to!(new_starts_at, new_ends_at, by: nil)
    with_lock do
      @moved_by = by
      update!(starts_at: new_starts_at,
              ends_at: new_ends_at,
              original_starts_at: original_starts_at || starts_at,
              times_rescheduled: times_rescheduled + 1)
      # The rain was about the old time: left open, the report would give the whole lesson back after it was taught.
      StudentWeatherReport.waiting.where(lesson_id: id).update_all(status: "closed", answered_at: Time.current, updated_at: Time.current) if saved_change_to_starts_at?
    end
  end

  # When the student's cancellation window closes: cancelling after it is late (CancellationWindow).
  # A lesson the coach booked as confirmed stays free to cancel until 24 hours after the student was
  # told (free_cancel_until), when that is later (spec, "Lessons the coach confirms").
  def cancellation_window_closes_at = [ cancellation_window_closes_before(starts_at), free_cancel_until ].compact.max

  # The same as people read it: a lesson moved sooner can start inside those 24 hours, and nobody cancels one that
  # has started.
  def free_to_cancel_until = [ cancellation_window_closes_at, starts_at ].min

  # When the coach must have answered a booking (spec, "Booking a lesson"): 1 hour before the
  # start, or by the start for a booking made less than 1 hour before it.
  def answer_by
    return self.class.answer_by_for(starts_at, asked_at: created_at) unless several_times?

    # A booking offering several times lapses only when the last can't be picked any more.
    times.map { self.class.answer_by_for(_1.starts_at, asked_at: created_at) }.max
  end

  # Every time a booking offers, earliest first: its own time, or each of several. Once accepted, its
  # own time is the one picked.
  def times
    return [ RescheduleRequest::OfferedTime.new(starts_at, ends_at) ] unless several_times?

    booking_times.map { RescheduleRequest::OfferedTime.new(_1.starts_at, _1.ends_at) }.sort_by(&:starts_at)
  end

  def several_times? = booking_times.size > 1

  # Nobody answered the request or the lesson link in time, so it was never booked.
  def expired? = status == "cancelled" && LessonEvent::CANCELLATION_KINDS[cancellation&.reason] == "expired"

  # Then it is never on again by itself: a holiday taken away leaves it cancelled (Holidays::Change, StudentHolidays::Change),
  # as the student was told that the money comes back, and nobody would pay for it.
  def old_app_money_back? = paid_in_old_app == true && Lesson.old_app_money_back.exists?(id)

  # Staff's standing word that what the old app took for it went back (OldAppRefund), or nil.
  def old_app_given_back = (old_app_refunds.find { !_1.undone? } if paid_in_old_app)

  # HiCoach decided a disagreement about it for the student: what went back is what it decided.
  def refunded_by_hicoach? = disagreement&.refunded? || false

  # The usual start of the skipped week this lesson makes up, or nil.
  def make_up? = make_up_series_id.present?

  # The answer deadline for a request made at asked_at for a time starting at starts_at.
  def self.answer_by_for(starts_at, asked_at:)
    asked_at > starts_at - 1.hour ? starts_at : starts_at - 1.hour
  end

  # What the lesson costs: the hourly rate (rate_cents is a snapshot of it) for the lesson's length,
  # in whole cents, half a cent rounded up. 60 min -> rate, 90 min -> 1.5 x rate.
  def price_cents
    self.class.price_cents_for(rate_cents, duration_minutes)
  end

  # The lesson's length in whole minutes.
  def duration_minutes
    ((ends_at - starts_at) / 60).round
  end

  def self.price_cents_for(rate_cents, minutes)
    (rate_cents * minutes + 30) / 60
  end

  private

  def settle_credit = Credits::Settle.new(self, now: Time.current).call

  # accepted, declined or back on, and moved, as they happen.
  def record_step
    if saved_change_to_status?
      from, to = saved_change_to_status
      kind = if to == "class_made" then "accepted"
      elsif to == "confirmed" then from.start_with?("waiting") ? "accepted" : "back_on"
      # Declined with a Cancellation is another booking taking the time: the Cancellation records it.
      elsif to == "declined" && !Cancellation.exists?(lesson_id: id) then "declined"
      end
      LessonEvent.record!(self, kind, user: (answerer(from) if kind != "back_on"), data: { from: from }) if kind
    end
    return unless saved_change_to_starts_at? && status != "cancelled"

    LessonEvent.record!(self, "moved", user: @moved_by, data: { from: starts_at_before_last_save.iso8601, to: starts_at.iso8601 })
  end

  # Who made a lesson made in its status: the payer asked for a booking; the coach sent a link, or
  # booked it as confirmed.
  def maker
    case status
    when "waiting_for_coach" then @asked_by || payer
    when "waiting_for_student" then coach_profile.user
    when "confirmed" then (coach_profile.user if created_via == "coach_confirmed")
    end
  end

  # Who answers a lesson waiting in this status: the coach for a booking, the payer for a link.
  def answerer(waiting_status)
    case waiting_status
    when "waiting_for_coach" then coach_profile.user
    when "waiting_for_student" then payer
    end
  end

  def ends_after_start
    return if starts_at.blank? || ends_at.blank?
    errors.add(:ends_at, "must be after the start") unless ends_at > starts_at
  end
end
