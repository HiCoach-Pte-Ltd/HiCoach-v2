# A package a coach offers (spec, "Lesson packages" and "Package money"): a number of hours of one
# sport at one price, how long the credit lasts once bought, and when the coach is paid for it. A
# deleted package stays as a row (status "deleted") so what was bought from it can still name it.
class CreatePackages < ActiveRecord::Migration[8.1]
  def change
    create_table :packages, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.integer :hours, null: false
      t.integer :price_cents, null: false
      t.integer :expiry_weeks, null: false, default: 52
      # "per_lesson" or "upfront".
      t.string :payout, null: false, default: "per_lesson"
      # "active", "paused" or "deleted".
      t.string :status, null: false, default: "active"
      t.timestamps
    end
  end
end
