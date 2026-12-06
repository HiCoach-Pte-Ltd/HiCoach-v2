class CalendarConnection < ApplicationRecord
  belongs_to :user

  # Keys come from environment variables (set in config/application.rb).
  encrypts :access_token, :refresh_token

  validates :google_account, presence: true
end
