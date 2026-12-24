# A withdrawal that was sent twice and arrived twice (M212): what went out a second time, which is off the coach's wallet, since
# when, and who of HiCoach's staff dealt with it.
class AddPaidTwiceToWithdrawals < ActiveRecord::Migration[8.1]
  def change
    add_column :withdrawals, :extra_cents, :integer, null: false, default: 0
    add_column :withdrawals, :extra_at, :datetime
    add_column :withdrawals, :extra_dealt_at, :datetime
    add_reference :withdrawals, :extra_dealt_by, type: :uuid, foreign_key: { to_table: :users }
  end
end
