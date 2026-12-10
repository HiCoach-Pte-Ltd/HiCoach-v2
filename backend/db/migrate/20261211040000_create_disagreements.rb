# The dispute log: a student or coach who disagrees about a lesson, the other side's answer and
# HiCoach's decision (spec, "Weather reports, coach no-show and contests", Joshua, 11 Dec 2026).
class CreateDisagreements < ActiveRecord::Migration[8.1]
  def change
    create_table :disagreements, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.string :side, null: false
      t.references :opened_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :opened_at, null: false
      t.text :reason, null: false
      t.references :replied_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :replied_at
      t.text :reply
      t.string :outcome
      t.references :decided_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :decided_at
      t.text :decision
      t.timestamps
    end
    add_index :disagreements, :decided_at
  end
end
