# Whether Apple Calendar was on when staff switched the account off. It goes with the iPhone's sign-in then, so this is
# what is left of it when the account is switched on again (Admin::AccountSwitches).
class AddAppleCalendarWasOnToAccountSwitches < ActiveRecord::Migration[8.1]
  def change = add_column(:account_switches, :apple_calendar_was_on, :boolean, null: false, default: false)
end
