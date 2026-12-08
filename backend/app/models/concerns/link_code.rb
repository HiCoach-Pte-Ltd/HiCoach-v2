# The random code in a link's address (lesson links and group class links): 10 Crockford base-32
# characters (no I, L, O or U) from a secure random source, shown as two groups of five
# ("K7QM4-XP2RD"). The address carries the code and nothing personal.
module LinkCode
  extend ActiveSupport::Concern

  ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ".chars.freeze
  CODE_LENGTH = 10

  included do
    validates :code, presence: true, uniqueness: true, length: { is: CODE_LENGTH }

    before_validation :generate_code, on: :create, if: -> { code.blank? }
  end

  class_methods do
    # "K7QM4XP2RD" or "k7qm4-xp2rd" -> "K7QM4XP2RD"; I and L read as 1, O as 0 (Crockford's rule).
    def normalize(code)
      code.to_s.upcase.delete("-").tr("ILO", "110")
    end

    def find_by_code(code)
      find_by(code: normalize(code))
    end
  end

  # "K7QM4-XP2RD"
  def display_code = "#{code[0, 5]}-#{code[5, 5]}"

  private

  def generate_code
    loop do
      self.code = Array.new(CODE_LENGTH) { ALPHABET[SecureRandom.random_number(ALPHABET.size)] }.join
      break unless self.class.exists?(code: code)
    end
  end
end
