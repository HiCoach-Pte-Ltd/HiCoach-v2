# One time HiCoach's staff extended a batch of credit's expiry (Admin::ExtendCredit): who, the dates
# before and after, and the reason they typed.
class CreditExtension < ApplicationRecord
  belongs_to :credit_batch
  belongs_to :staff, class_name: "User"

  validates :previous_expires_on, :expires_on, :reason, presence: true
end
