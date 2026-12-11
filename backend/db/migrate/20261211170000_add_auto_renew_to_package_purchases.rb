# Package auto-renew (spec, "Lesson packages", 11 Dec 2026). A purchase made before this had no box
# to uncheck, so it doesn't renew; purchases from now on do unless the student unchecks it.
class AddAutoRenewToPackagePurchases < ActiveRecord::Migration[8.1]
  def change
    change_table :package_purchases, bulk: true do |t|
      t.boolean :auto_renew, default: false, null: false
      # When the student was told the package will renew (1 hour of its credit left).
      t.datetime :renew_notice_at
      # When the renewal was tried, or found it couldn't be: it is tried once.
      t.datetime :renewed_at
      # One paid renewal each; tries that failed are kept beside it.
      t.references :renewed_from, type: :uuid, foreign_key: { to_table: :package_purchases },
                                  index: { unique: true, where: "status = 'paid'", name: "index_package_purchases_on_renewed_from_paid_once" }
    end
  end
end
