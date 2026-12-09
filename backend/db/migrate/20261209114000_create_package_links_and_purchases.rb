# Buying a package (spec, "Payment links", "Lesson packages" and "Package money"). A package link is
# the private address a coach sends, hicoach.app/p/CODE. A purchase is one student's payment for a
# package, with the package as it was when they paid; the credit it gives is a CreditBatch, and the
# coach's money for it is recorded on the purchase as it reaches their wallet.
class CreatePackageLinksAndPurchases < ActiveRecord::Migration[8.1]
  def change
    create_table :package_links, id: :uuid do |t|
      t.string :code, null: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :package, type: :uuid, null: false, foreign_key: true
      # The login the coach sent it to; nil for a new student, until someone buys through it.
      t.references :payer, type: :uuid, foreign_key: { to_table: :users }
      # Who the coach picked it for (the payer's child, or the payer), to show the coach.
      t.references :learner, type: :uuid, foreign_key: true
      t.references :claimed_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :claimed_at
      t.datetime :cancelled_at
      t.timestamps
      t.index :code, unique: true
    end

    create_table :package_purchases, id: :uuid do |t|
      t.references :package, type: :uuid, null: false, foreign_key: true
      t.references :package_link, type: :uuid, foreign_key: true, index: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :sport, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      # The package as it was when bought.
      t.integer :hours, null: false
      t.integer :price_cents, null: false
      t.integer :expiry_weeks, null: false
      t.string :payout, null: false
      # "starting", "paid" or "failed".
      t.string :status, null: false, default: "starting"
      t.string :intent_id
      t.string :failure_code
      t.datetime :paid_at
      # What was taken from the card: the price, or 0 on a site where payments are off.
      t.integer :charged_cents, null: false, default: 0
      # What has reached the coach's wallet so far, for how many minutes of the credit (of which
      # expired unused), and when the last of it did.
      t.integer :paid_out_cents, null: false, default: 0
      t.integer :earned_minutes, null: false, default: 0
      t.integer :expired_minutes, null: false, default: 0
      t.datetime :settled_at
      t.timestamps
      t.index :intent_id, unique: true
      t.index :package_link_id
      # A link is bought once.
      t.index :package_link_id, unique: true, where: "status = 'paid'", name: "index_package_purchases_on_link_paid_once"
    end

    add_reference :credit_batches, :package_purchase, type: :uuid, foreign_key: true
    add_reference :coach_earnings, :package_purchase, type: :uuid, foreign_key: true
  end
end
