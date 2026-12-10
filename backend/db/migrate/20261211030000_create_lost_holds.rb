# A lesson whose card hold was lost too close to its start to cancel it, and the coach's choice to
# teach it or call it off (spec, "A hold lost close to the lesson", Joshua, 11 Dec 2026).
class CreateLostHolds < ActiveRecord::Migration[8.1]
  def change
    create_table :lost_holds, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.references :card_payment, type: :uuid, null: false, foreign_key: true
      t.string :status, null: false, default: "waiting"
      t.datetime :answered_at
      t.references :answered_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
