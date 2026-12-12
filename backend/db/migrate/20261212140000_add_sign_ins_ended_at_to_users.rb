# Switching an account off ends every sign-in it had, for good (docs/requirements.md, "Accounts that
# are switched off"). A browser's sign-in is checked against this time (Identity::Access.stamp), so
# one from before stays ended after the account is switched on again.
class AddSignInsEndedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :sign_ins_ended_at, :datetime
  end
end
