class CreateCoachMoneyTables < ActiveRecord::Migration[8.1]
  def change
    create_table :withdrawals, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.integer :amount_cents, null: false   # SGD cents
      t.datetime :requested_at, null: false
      t.date :paid_on, null: false           # Singapore date
      t.string :status, null: false, default: "requested"
      t.timestamps
    end

    create_table :coach_earnings, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :lesson, type: :uuid, null: true, foreign_key: true
      t.references :withdrawal, type: :uuid, null: true, foreign_key: true
      t.integer :amount_cents, null: false   # SGD cents, after fees
      t.string :source, null: false
      t.datetime :earned_at, null: false
      t.timestamps
    end
    add_index :coach_earnings, [ :coach_profile_id, :earned_at ]
  end
end
