# A phone that can be sent push notices, for one sign-in (PushDevices). The database removes the row
# with its allowlisted_jwts row, so it never outlives the sign-in. Use PushDevices to change it.
class PushDevice < ApplicationRecord
  PLATFORMS = %w[ios android].freeze

  belongs_to :user
  belongs_to :allowlisted_jwt
end
