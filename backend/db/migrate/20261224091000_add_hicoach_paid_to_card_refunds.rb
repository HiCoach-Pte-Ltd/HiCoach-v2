# What staff answered when they marked a refund as settled by hand: whether the student got this money from HiCoach. No: the
# bank gave it to them. Empty until it is settled.
class AddHicoachPaidToCardRefunds < ActiveRecord::Migration[8.1]
  def change = add_column(:card_refunds, :hicoach_paid, :boolean)
end
