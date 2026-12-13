# Every push HiCoach tried to send, one row a phone a try (slice 8, piece 3): what it said, what it
# opens and what became of it. Kept 90 days (docs/data-retention.md, notifications); deleting older
# rows is slice 15's clean-up job. The row stays when the phone goes (push_device_id becomes empty)
# and goes with its notice or its person.
class CreatePushMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :push_messages, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :push_device, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :notification, type: :uuid, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.string :title, null: false
      t.text :body, null: false
      t.string :address, null: false
      t.boolean :alarm, null: false
      t.string :outcome, null: false
      t.text :answer
      t.timestamps
      t.index %i[user_id created_at]
      t.check_constraint "outcome IN ('sent', 'recorded_only', 'failed')", name: "push_messages_outcome"
    end
  end
end
