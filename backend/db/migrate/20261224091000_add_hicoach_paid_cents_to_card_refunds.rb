# What staff answered when they marked a refund as settled by hand: how much of it the student got from HiCoach. 0: the
# bank's money covers all of it. Empty until it is settled.
class AddHicoachPaidCentsToCardRefunds < ActiveRecord::Migration[8.1]
  def change = add_column(:card_refunds, :hicoach_paid_cents, :integer)
end
