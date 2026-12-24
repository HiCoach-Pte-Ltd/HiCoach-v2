# What of HiCoach's fee on a package went back with the money a student's bank took (PackageFeeChange). Starts empty: a
# dispute from before gets its row when Airwallex next says something about it.
class CreatePackageFeeChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :package_fee_changes, id: :uuid do |t|
      t.references :package_purchase, type: :uuid, null: false, foreign_key: true
      t.integer :amount_cents, null: false
      t.datetime :changed_at, null: false
      t.timestamps
    end
  end
end
