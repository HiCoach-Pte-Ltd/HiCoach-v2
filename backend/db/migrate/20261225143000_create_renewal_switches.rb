# Each time staff let packages renew by themselves (RenewalSwitch), kept as the record of who did it and why.
# With no row they don't renew, so a server starts with it off.
class CreateRenewalSwitches < ActiveRecord::Migration[8.1]
  def change
    create_table :renewal_switches, id: :uuid do |t|
      t.text :reason, null: false
      t.references :started_by, type: :uuid, foreign_key: { to_table: :users }
      t.references :ended_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :started_at, null: false
      t.datetime :ended_at
      t.timestamps
      t.index "(ended_at IS NULL)", unique: true, where: "ended_at IS NULL", name: "index_renewal_switches_one_standing"
    end
  end
end
