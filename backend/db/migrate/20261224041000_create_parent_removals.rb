class CreateParentRemovals < ActiveRecord::Migration[8.1]
  def change
    create_table :parent_removals, id: :uuid do |t|
      t.uuid :learner_id, null: false
      t.uuid :parent_id, null: false
      t.uuid :staff_id, null: false
      t.text :note, null: false
      t.datetime :created_at, null: false
    end
    add_index :parent_removals, :learner_id
    add_index :parent_removals, :parent_id
    add_index :parent_removals, :staff_id
  end
end
