# One of the times a booking offers when it offers several (another time for a skipped week): the
# coach accepts it at one of them (Requests::AcceptBooking).
class BookingTime < ApplicationRecord
  belongs_to :lesson

  validates :starts_at, :ends_at, presence: true
end
