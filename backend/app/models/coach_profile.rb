class CoachProfile < ApplicationRecord
  SLUG_FORMAT = /\A[a-z0-9]+(-[a-z0-9]+)*\z/

  belongs_to :user
  has_many :coach_sports, dependent: :destroy
  has_many :sports, through: :coach_sports
  has_many :coach_students, dependent: :destroy
  has_many :weekly_availabilities, dependent: :destroy
  has_many :coach_holidays, dependent: :destroy
  has_many :coach_earnings, dependent: :destroy
  has_many :withdrawals, dependent: :destroy
  has_many :penalty_points, dependent: :destroy

  before_validation :generate_slug, on: :create, if: -> { slug.blank? }

  validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT }

  private

  # "Daniel Reyes" -> daniel-reyes, then daniel-reyes-2, -3 ... until free.
  def generate_slug
    base = user&.name.to_s.parameterize
    return if base.blank?

    candidate = base
    n = 2
    while CoachProfile.exists?(slug: candidate)
      candidate = "#{base}-#{n}"
      n += 1
    end
    self.slug = candidate
  end
end
