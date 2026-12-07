# A lesson or a series the coach sends as a private link (spec, "Payment links"). The address carries a
# random code and nothing personal: 10 Crockford base-32 characters (no I, L, O or U) from a secure
# random source, shown as two groups of five ("K7QM4-XP2RD"). Once claimed, only the claiming account
# can confirm through it.
class LessonLink < ApplicationRecord
  ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ".chars.freeze
  CODE_LENGTH = 10
  PLACE_CHOSEN_BY = %w[coach student].freeze
  # Why an open link closed before anyone confirmed it: another booking took its time.
  CLOSED_REASONS = %w[taken].freeze

  belongs_to :coach_profile
  belongs_to :lesson, optional: true
  belongs_to :recurring_series, optional: true
  belongs_to :claimed_by, class_name: "User", optional: true

  validates :code, presence: true, uniqueness: true, length: { is: CODE_LENGTH }
  validates :place_chosen_by, inclusion: { in: PLACE_CHOSEN_BY }
  validates :closed_reason, inclusion: { in: CLOSED_REASONS }, allow_nil: true
  validate :lesson_or_series

  before_validation :generate_code, on: :create, if: -> { code.blank? }

  # "K7QM4XP2RD" or "k7qm4-xp2rd" -> "K7QM4XP2RD"; I and L read as 1, O as 0 (Crockford's rule).
  def self.normalize(code)
    code.to_s.upcase.delete("-").tr("ILO", "110")
  end

  def self.find_by_code(code)
    find_by(code: normalize(code))
  end

  # "K7QM4-XP2RD"
  def display_code = "#{code[0, 5]}-#{code[5, 5]}"

  def url = WebAddress.url("l/#{display_code}")

  # The lesson the link is about: the one-off lesson, or a series' first lesson.
  def first_lesson
    lesson || recurring_series&.lessons&.order(:starts_at)&.first
  end

  private

  def generate_code
    loop do
      self.code = Array.new(CODE_LENGTH) { ALPHABET[SecureRandom.random_number(ALPHABET.size)] }.join
      break unless LessonLink.exists?(code: code)
    end
  end

  def lesson_or_series
    errors.add(:base, "a link is for a lesson or a series") unless lesson_id.present? ^ recurring_series_id.present?
  end
end
