# One side of a coach's ID, as a picture in the private bucket for IDs under key (Coach::IdPictures). The row is made when the
# upload link is given. sent_at: the coach sent it for checking. delete_at: staff no longer have to look at it, and the file is deleted from then on
# (again, by ClearIdPicturesJob, if the bucket couldn't, or while its upload link still worked).
class IdPicture < ApplicationRecord
  SIDES = %w[front back].freeze
  TYPES = { "image/jpeg" => "jpg", "image/png" => "png" }.freeze
  MAX_BYTES = 10.megabytes

  belongs_to :coach_profile

  validates :side, inclusion: { in: SIDES }
  validates :content_type, inclusion: { in: TYPES.keys }
  validates :key, presence: true

  # What staff still have to look at.
  scope :waiting, -> { where(delete_at: nil).where.not(sent_at: nil) }
end
