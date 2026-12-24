class CreateEmailChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :email_changes, id: :uuid do |t|
      t.uuid :user_id, null: false
      t.uuid :staff_id, null: false
      t.string :from_email, null: false
      t.string :to_email, null: false
      t.text :note, null: false
      t.datetime :created_at, null: false
    end
    add_index :email_changes, :user_id
    add_index :email_changes, :staff_id
  end
end
