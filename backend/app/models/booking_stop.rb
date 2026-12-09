# A stop HiCoach's staff put on a login (Admin::BookingStops): while it stands, the login can't book,
# confirm a lesson link, buy a package or join a class. Lessons already booked, weekly ones
# included, carry on. At most one stands at a time; lifted ones are kept.
class BookingStop < ApplicationRecord
  REASON_MAX = 500

  belongs_to :user
  belongs_to :stopped_by, class_name: "User"
  belongs_to :lifted_by, class_name: "User", optional: true

  validates :reason, :stopped_at, presence: true
  validates :reason, length: { maximum: REASON_MAX }

  scope :standing, -> { where(lifted_at: nil) }

  def self.stopped?(user) = !user.nil? && standing.exists?(user_id: user.id)
end
