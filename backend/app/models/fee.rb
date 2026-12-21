# HiCoach's fee from one day on (spec, "Changing the fee"): the percentage in hundredths of a percent (360
# is 3.6%), the amount for each payment, and for a package the amount and the amount for each hour. The sums
# are Fees::Sums; which fee a lesson or a purchase has is HasFee.
#
# The rows are the history and the log: the first is the fee HiCoach started with (nobody entered it), each
# later one a change staff entered (Fees::Change), with who and when (created_at). Its numbers and its start
# never change once it is saved. A change that hasn't started can be cancelled, which keeps the row.
class Fee < ApplicationRecord
  include Fees::Sums

  belongs_to :entered_by, class_name: "User", optional: true
  belongs_to :cancelled_by, class_name: "User", optional: true

  attr_readonly :percent_hundredths, :flat_cents, :package_flat_cents, :package_hour_cents, :starts_at

  # Not cancelled: in force now, earlier, or still to come.
  scope :kept, -> { where(cancelled_at: nil) }

  def cancelled? = !cancelled_at.nil?

  # The fee HiCoach started with: nobody entered it.
  def first? = starts_at == Fees::FIRST_STARTS_AT
end
