# Each time staff closed HiCoach for a short while (Paused), kept as the record of who did it and why.
class CreatePauses < ActiveRecord::Migration[8.1]
  def change
    create_table :pauses, id: :uuid do |t|
      t.text :reason, null: false
      t.boolean :sign_in_shut, null: false, default: false
      t.boolean :cards_stopped, null: false, default: false
      t.string :let_in_emails, array: true, null: false, default: []
      t.references :started_by, type: :uuid, foreign_key: { to_table: :users }
      t.references :ended_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :started_at, null: false
      t.datetime :ended_at
      t.timestamps
      t.index "(ended_at IS NULL)", unique: true, where: "ended_at IS NULL", name: "index_pauses_one_standing"
    end
  end
end
