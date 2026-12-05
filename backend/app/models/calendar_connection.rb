class CalendarConnection < ApplicationRecord
  belongs_to :user

  # Keys come from environment variables (config.active_record.encryption in production.rb).
  encrypts :access_token, :refresh_token

  validates :google_account, presence: true
end
