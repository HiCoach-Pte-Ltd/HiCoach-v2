class StudentHoliday < ApplicationRecord
  include WholeDays

  belongs_to :learner
  belongs_to :set_by, class_name: "User"
  belongs_to :coach_profile, optional: true # present when a coach set the holiday
  # A lesson that stays cancelled when the holiday is removed keeps its cancellation.
  has_many :cancellations, dependent: :nullify

  validates :starts_on, :ends_on, presence: true
  validate :ends_on_or_after_start

  def set_by_coach?
    coach_profile_id.present?
  end

  # Whether a press that cancelled something late with this coach, at that moment or in that time, waived the charges as
  # asked (waive). A late lesson the coach waived by hand since counts as waived, but not as waived by the press.
  def late_charges_as_asked?(waive, cancelled_at:)
    lessons = cancellations.where(cancelled_at: cancelled_at).select(&:charged?)
    # Waived, a class place given up late costs nothing.
    places = GroupClassPlace.where(learner: learner, cancelled_at: cancelled_at).joins(:group_class).where(group_classes: { coach_profile_id: coach_profile_id })
                            .select { GroupClasses::LateCancel.late?(_1, now: _1.cancelled_at) }
    places.all? { _1.late_charge_cents.nil? == waive } &&
      (waive ? lessons.all?(&:waived_at) : lessons.none? { _1.waived_at == _1.cancelled_at })
  end

  private

  def ends_on_or_after_start
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, "must be on or after the start date") if ends_on < starts_on
  end
end
