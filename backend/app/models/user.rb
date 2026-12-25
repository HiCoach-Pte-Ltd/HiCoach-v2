class User < ApplicationRecord
  ROLES = %w[student coach parent admin].freeze

  # Tokens live in the allowlisted_jwts table; deleting a row revokes that token.
  include Devise::JWT::RevocationStrategies::Allowlist

  # Asked at every request of the app, with its token: a sign-in still in use is kept (AllowlistedJwt#used!).
  def self.jwt_revoked?(payload, user)
    !user.allowlisted_jwts.find_by(payload.slice("jti", "aud"))&.used!(Time.zone.at(payload["exp"]))
  end

  # A new sign-in: 30 days, until it is used again.
  def on_jwt_dispatch(_token, payload)
    allowlisted_jwts.create!(jti: payload["jti"], aud: payload["aud"], exp: AllowlistedJwt::KEPT_FOR.from_now)
  end

  # Password is optional: Google and Apple logins have none (encrypted_password is NULL,
  # and Devise never matches a NULL password, not even an empty one).
  devise :database_authenticatable, :jwt_authenticatable, jwt_revocation_strategy: self

  # The code in the link that stops reminder emails (Emails.stop_url): it works while the login keeps the address it was
  # sent to. The address itself isn't readable in it.
  generates_token_for(Emails::STOP_PURPOSE) { Digest::SHA256.hexdigest(email.downcase) }

  has_one :coach_profile, dependent: :destroy
  has_many :guardian_links, foreign_key: :parent_id, inverse_of: :parent, dependent: :destroy
  has_many :learners, dependent: :nullify
  has_many :calendar_connections, dependent: :destroy
  has_many :apple_links, dependent: :destroy
  has_many :calendar_busy_blocks, dependent: :destroy
  has_many :notifications, dependent: :delete_all
  has_many :payment_cards, dependent: :destroy
  # The reviews of coaches the login wrote.
  has_many :reviews, foreign_key: :author_id, inverse_of: :author, dependent: :delete_all
  # The coaches the login keeps in "Your favourites".
  has_many :favourites, dependent: :delete_all
  has_many :route_request_shares, dependent: :delete_all
  # The record of who switched the account off and on is never deleted with it: deleting the user is refused.
  has_many :account_switches, dependent: :restrict_with_exception

  validates :email, presence: true
  # A closed account keeps its email, and its person may start again with it.
  validates :email, uniqueness: { case_sensitive: false, conditions: -> { where(closed_at: nil) } }, unless: :closed_at
  validates :name, presence: true
  # A name a person types for themselves.
  NAME_MAX = 80
  NAME_ASK = "Type your name, up to #{NAME_MAX} characters.".freeze

  # The name as typed, tidied. Refused (invalid_name) when it is empty, too long or holds a blocked word.
  def self.given_name(text)
    name = text.to_s.squish
    raise Requests::Refused.new("invalid_name", NAME_ASK) unless name.present? && name.length <= NAME_MAX

    BlockedWords.check!(name, code: "invalid_name")
    name
  end

  # Takes the name the person typed (given_name), for the login and for their own learner, the name their coaches
  # see on lessons and in the student list. Their children keep theirs.
  def take_name!(text)
    name = self.class.given_name(text)
    transaction do
      update!(name: name, name_needed: false)
      learners.each { _1.update!(name: name) }
    end
  end
  # "+6591234567" (WhatsappNumber.normalize); nil until the person has been asked.
  validates :whatsapp_number, format: { with: WhatsappNumber::FORMAT }, allow_nil: true
  validate :roles_are_known

  # The saved card that can be charged: the active one, unless it has expired.
  def usable_card(today = Time.current.in_time_zone("Asia/Singapore").to_date)
    card = payment_cards.active.first
    card unless card.nil? || card.expired?(today)
  end

  # Records that they used the app or the student pages now, at most once an hour (the admin
  # panel's "Last seen"). Skips validations and updated_at: it is a note, not a change they made.
  SEEN_EVERY = 1.hour

  def seen!(now = Time.current)
    update_column(:last_seen_at, now) if last_seen_at.nil? || last_seen_at <= now - SEEN_EVERY
  end

  # Keeps a WhatsApp number (WhatsappNumber.normalize has read it). One in place of another tells them; the first doesn't.
  def take_whatsapp_number!(number)
    with_lock do
      was = whatsapp_number
      update!(whatsapp_number: number)
      Notify.record(user: self, kind: "whatsapp_number_changed", data: { to_coach: coach_profile.present? }) if was.present? && was != number
    end
  end

  # Brought over from the old app by the v1 import (Import::V1::People records each one).
  def moved_from_v1?
    V1Import.exists?(v2_table: "users", v2_id: id)
  end

  def has_role?(role)
    roles.include?(role.to_s)
  end

  # Whether they can sign in with a password: not with Google or Apple only.
  def password_set? = encrypted_password.present?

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
