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
  has_many :old_slugs, class_name: "CoachProfileOldSlug", dependent: :destroy
  has_many :lesson_links, dependent: :destroy
  has_many :invited_students, dependent: :destroy

  before_validation :generate_slug, on: :create, if: -> { slug.blank? }

  validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT }
  validate :slug_not_kept_by_another_coach

  # The booking page's address, e.g. "https://hicoach.app/daniel-reyes" (WebAddress).
  def booking_page_url = WebAddress.url(slug)

  private

  # An old address is never given to another coach (spec, 7 Dec 2026).
  def slug_not_kept_by_another_coach
    errors.add(:slug, :taken) if CoachProfileOldSlug.where(slug: slug).where.not(coach_profile_id: id).exists?
  end

  # "Daniel Reyes" -> daniel-reyes, then daniel-reyes-2, -3 ... until free.
  def generate_slug
    base = user&.name.to_s.parameterize
    return if base.blank?

    candidate = base
    n = 2
    while CoachProfile.exists?(slug: candidate) || CoachProfileOldSlug.exists?(slug: candidate)
      candidate = "#{base}-#{n}"
      n += 1
    end
    self.slug = candidate
  end
end
