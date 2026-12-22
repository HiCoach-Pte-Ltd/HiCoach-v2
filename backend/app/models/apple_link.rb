# A person's Sign in with Apple as Apple knows it (Identity::AppleLinks): the token Apple gave HiCoach for it, used
# only to end it when the account closes. One for each Apple client they signed in through: the iPhone app
# (com.app.hiCoach) or the web's Services ID, since Apple takes a token back only under the client it was given to.
class AppleLink < ApplicationRecord
  belongs_to :user

  # Keys come from environment variables (set in config/application.rb).
  encrypts :refresh_token
end
