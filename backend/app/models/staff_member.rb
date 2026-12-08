# Someone on the admin panel's staff list (spec, "Admin panel sign-in", Decided 8 Dec 2026): only a
# HiCoach Google Workspace account on this list can sign in. user is set at their first sign-in.
# Removing someone keeps the row (removed_at), so the log of chat openings still names them.
class StaffMember < ApplicationRecord
  # HiCoach's Google Workspace domain; STAFF_GOOGLE_DOMAIN changes it (for a test domain on staging).
  def self.domain = ENV.fetch("STAFF_GOOGLE_DOMAIN", "hicoach.app").downcase

  belongs_to :user, optional: true
  belongs_to :added_by, class_name: "User", optional: true
  belongs_to :removed_by, class_name: "User", optional: true

  scope :active, -> { where(removed_at: nil) }

  # Kept and looked up in lower case without spaces, so " Sam@HiCoach.app " is sam@hicoach.app.
  normalizes :email, with: ->(email) { email.strip.downcase }
  validates :email, presence: true
  validate :on_staff_domain
  validates :email, uniqueness: { conditions: -> { active } }, unless: :removed_at

  # Whether this login is on the list now.
  def self.active_user?(user) = user.present? && active.exists?(user_id: user.id)

  def removed? = removed_at.present?

  private

  def on_staff_domain
    errors.add(:email, "must be a @#{self.class.domain} address") unless email.to_s.end_with?("@#{self.class.domain}")
  end
end
