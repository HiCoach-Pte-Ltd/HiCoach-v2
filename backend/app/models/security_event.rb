# The security log (docs/data-retention.md): one row each time someone signs in or sets a new password, kept for
# 1 year (Retention). It says who, when, how and where only. Tries that fail aren't in it, and nor is an internet
# address or a phone's details, which the policy doesn't name (docs/roadmap.md, "Questions for Joshua").
class SecurityEvent < ApplicationRecord
  KINDS = %w[sign_in password_changed].freeze
  # How: the sign-in button used, the email and password (for a new password, the old one typed), the code
  # emailed to someone who forgot theirs, or a parent taking the login over (Identity::ParentTakesOver).
  WAYS = %w[google apple password password_reset parent].freeze
  PLACES = %w[app web admin].freeze

  belongs_to :user

  validates :kind, inclusion: { in: KINDS }
  validates :way, inclusion: { in: WAYS }
  validates :place, inclusion: { in: PLACES }

  def self.signed_in(user, way:, place:) = create!(user: user, kind: "sign_in", way: way, place: place)
end
