# A class several students join through one link (spec, "Group classes", answers of 8 Dec 2026):
# anyone with the link can join while there is space, and each student confirms separately. A
# one-off class holds the coach's time only once one student has joined. One week of a weekly
# class (group_class_series) holds it from the day the class is made, and is shared through the
# series' link. rates is the coach's hourly rate per student by class size (GroupClasses::Rates),
# with a rate for every size from min_students to capacity.
class GroupClass < ApplicationRecord
  include LinkCode

  # How many students a class can take.
  CAPACITIES = (2..30)
  # open: can be joined until it starts. taken: another booking took its time before anyone joined.
  # cancelled: it isn't happening, for one of CANCEL_REASONS.
  STATUSES = %w[open taken cancelled].freeze
  # coach: the coach cancelled it. holiday: the coach set a holiday over it. too_few: fewer students
  # than it needs were in it at 8 pm the night before (GroupClasses::MinimumCheck).
  CANCEL_REASONS = %w[coach holiday too_few].freeze

  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :group_class_series, optional: true
  has_many :places, class_name: "GroupClassPlace", dependent: :destroy

  # Open classes with at least one student in.
  scope :with_students, -> { where(status: "open").where(id: GroupClassPlace.confirmed.select(:group_class_id)) }
  # The classes that hold their coach's time: open, and either a week of a weekly class or a
  # one-off class with at least one student in.
  scope :holding_time, lambda {
    where(status: "open").where("group_classes.group_class_series_id IS NOT NULL OR group_classes.id IN (?)",
                                GroupClassPlace.confirmed.select(:group_class_id))
  }

  validates :starts_at, :ends_at, :location_name, presence: true
  validates :capacity, inclusion: { in: CAPACITIES }
  validates :min_students, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :status, inclusion: { in: STATUSES }
  validates :cancelled_reason, inclusion: { in: CANCEL_REASONS }, allow_nil: true
  validate :minimum_fits, :ends_after_it_starts

  def weekly? = group_class_series_id.present?

  # Open and not started: it can still be joined, left or cancelled.
  def to_come?(now) = status == "open" && starts_at > now

  # The code in the link students join through: the series' for a week of a weekly class.
  def shared_code = weekly? ? group_class_series.display_code : display_code

  def url = WebAddress.url("g/#{shared_code}")

  # The class's own title, or "Tennis group class".
  def shown_title = title.presence || "#{sport.name} group class"

  def duration_minutes = ((ends_at - starts_at) / 60).round

  # How many students have joined.
  def joined = places.confirmed.count

  # "2 of 4 joined".
  def joined_line(count = joined) = "#{count} of #{capacity} joined"

  def rate_card = GroupClasses::Rates.new(rates)

  private

  def minimum_fits
    errors.add(:min_students, "can't be more than the class takes") if min_students && capacity && min_students > capacity
  end

  def ends_after_it_starts
    errors.add(:ends_at, "must be after the start") if starts_at && ends_at && ends_at <= starts_at
  end
end
