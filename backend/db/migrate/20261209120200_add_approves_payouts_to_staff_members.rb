# Only named staff approve the Sunday payouts (Decided, Joshua, 9 Dec 2026): the staff list says who.
class AddApprovesPayoutsToStaffMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :staff_members, :approves_payouts, :boolean, null: false, default: false
  end
end
