# Whether v1 was paid for a lesson moved from it (Joshua, 21 Dec 2026: "yes" to one line on a moved
# lesson, "Paid in the old app" or "Not paid in the old app"). Null for every lesson v2 made, and for a
# moved one with nothing to say. Read by Copy.old_app_paid; never used to charge or pay anyone.
class AddPaidInOldAppToLessons < ActiveRecord::Migration[8.0]
  def change
    add_column :lessons, :paid_in_old_app, :boolean
  end
end
