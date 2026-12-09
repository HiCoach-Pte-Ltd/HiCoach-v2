class CalendarConnection < ApplicationRecord
  belongs_to :user
  has_many :calendar_events, dependent: :delete_all

  # Keys come from environment variables (set in config/application.rb).
  encrypts :access_token, :refresh_token

  validates :google_account, presence: true

  # Connections HiCoach can still read busy times for.
  scope :readable, -> { where(access_lost_at: nil).where.not(refresh_token: nil) }

  def access_lost? = access_lost_at.present?

  # Google stopped HiCoach's access: the tokens go, and so do the busy times still to come, which
  # can no longer be kept up to date. The coach is asked to connect again.
  def lose_access!(now)
    update!(access_lost_at: now, access_token: nil, refresh_token: nil, token_expires_at: nil)
    user.calendar_busy_blocks.where("ends_at > ?", now).delete_all
  end

  # The calendar ids that block lesson times, among the calendars the account still has.
  def blocking_calendar_ids = blocking_ids & calendars.map { _1["id"] }
end
