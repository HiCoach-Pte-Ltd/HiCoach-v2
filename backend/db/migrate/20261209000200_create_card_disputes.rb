# A student disputing a card charge with their bank (spec, "Chargebacks"): what Airwallex says
# about each dispute, and the wallet entries it causes. A withdrawal that a chargeback is recovered
# from records how much was taken off it.
class CreateCardDisputes < ActiveRecord::Migration[8.1]
  def change
    create_table :card_disputes, id: :uuid do |t|
      t.references :card_payment, type: :uuid, null: false, foreign_key: true
      t.string :airwallex_id, null: false, index: { unique: true }
      t.string :stage, null: false
      t.string :status, null: false
      t.integer :amount_cents, null: false
      t.string :reason
      t.datetime :respond_by
      t.datetime :opened_at, null: false
      t.timestamps
    end

    add_reference :coach_earnings, :card_dispute, type: :uuid, foreign_key: true
    add_column :withdrawals, :reduced_cents, :integer, null: false, default: 0
  end
end
