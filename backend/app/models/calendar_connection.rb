# A person's calendar: their Google account (GoogleCalendar), or Apple Calendar on one iPhone
# (PhoneCalendars). An iPhone's belongs to the sign-in it was turned on in, and the database removes
# it with that allowlisted_jwts row, as it does a push phone. A connection's busy times go with it.
class CalendarConnection < ApplicationRecord
  PROVIDERS = %w[google iphone].freeze

  belongs_to :user
  belongs_to :allowlisted_jwt, optional: true
  has_many :calendar_events, dependent: :delete_all
  has_many :calendar_busy_blocks

  # Keys come from environment variables (set in config/application.rb).
  encrypts :access_token, :refresh_token

  validates :provider, inclusion: { in: PROVIDERS }
  validates :google_account, presence: true, if: :google?
  validates :phone_id, :allowlisted_jwt, presence: true, if: :iphone?

  scope :google, -> { where(provider: "google") }
  scope :iphone, -> { where(provider: "iphone") }
  # Google connections HiCoach can still read busy times for.
  scope :readable, -> { google.where(access_lost_at: nil).where.not(refresh_token: nil) }
  # Connections whose busy times are kept up to date: Google's that can be read, and iPhones', whose
  # times the phone sends.
  scope :with_busy_times, -> { readable.or(iphone) }

  # The person's calendar connection (one per person in practice), or nil.
  def self.of(user) = user && where(user_id: user.id).order(:created_at).last

  # Whether every calendar a line names is Google's (spec, slice 9's choice 12): users are the people
  # whose calendars it names; those with none are left out. One query, reading only ids and providers.
  # A Google connection that lost its access still counts as Google: the line says which calendar the
  # lesson leaves, and that is still the Google account.
  def self.all_google?(users)
    ids = users.compact.map(&:id)
    # Ordered so that each person's latest connection is the one kept, as `of` reads it.
    where(user_id: ids).order(:created_at).pluck(:user_id, :provider).to_h.values.all?("google")
  end

  def google? = provider == "google"
  def iphone? = provider == "iphone"

  def access_lost? = access_lost_at.present?
  # As the scope: a Google connection whose access HiCoach still holds.
  def readable? = google? && !access_lost? && refresh_token.present?

  # Google stopped HiCoach's access: the tokens go, and so do the busy times still to come, which
  # can no longer be kept up to date. The person is asked to connect again. Returns whether it was lost
  # by this call: false when another run lost it first, or the person has connected again or disconnected.
  def lose_access!(now)
    refused = refresh_token
    with_lock do
      next false if access_lost? || refresh_token != refused

      update!(access_lost_at: now, access_token: nil, refresh_token: nil, token_expires_at: nil)
      calendar_busy_blocks.where("ends_at > ?", now).delete_all
      true
    end
  rescue ActiveRecord::RecordNotFound
    false
  end

  # The calendar ids that block lesson times, among the calendars the account still has.
  def blocking_calendar_ids = blocking_ids & calendars.map { _1["id"] }
end
