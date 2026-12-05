class User < ApplicationRecord
  ROLES = %w[student coach parent admin].freeze

  # Password is optional: Google and Apple logins have none. JWT strategy comes in Task 2.
  devise :database_authenticatable

  has_one :coach_profile, dependent: :destroy
  has_many :guardian_links, foreign_key: :parent_id, inverse_of: :parent, dependent: :destroy
  has_many :learners, dependent: :nullify
  has_many :calendar_connections, dependent: :destroy
  has_many :calendar_busy_blocks, dependent: :destroy

  validates :email, presence: true, uniqueness: { case_sensitive: false }
  validates :name, presence: true
  validate :roles_are_known

  def has_role?(role)
    roles.include?(role.to_s)
  end

  # Passwords are optional (social login), so skip Devise's password presence check.
  def password_required?
    false
  end

  private

  def roles_are_known
    unknown = Array(roles) - ROLES
    errors.add(:roles, "contains unknown roles: #{unknown.join(', ')}") if unknown.any?
  end
end
