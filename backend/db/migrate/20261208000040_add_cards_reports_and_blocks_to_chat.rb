# Chat's cards, Report and Block (spec, "Chat, 8 Dec 2026").
#
# A message can be a card: `card` says which ("lesson" or "booking_page"; null for plain text), and a
# lesson card points at the lesson link it shows. If that link is deleted with its lesson, the card
# stays in the chat and reads "No longer open".
#
# A block is kept on the conversation, one time for each side, since there is one conversation for
# each coach and person. A report keeps who sent it and what they wrote, for the admin panel.
class AddCardsReportsAndBlocksToChat < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :card, :string
    add_reference :messages, :lesson_link, type: :uuid, foreign_key: { on_delete: :nullify }

    add_column :conversations, :blocked_by_coach_at, :datetime
    add_column :conversations, :blocked_by_person_at, :datetime

    create_table :chat_reports, id: :uuid do |t|
      t.references :conversation, type: :uuid, null: false, foreign_key: true
      t.references :reporter, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :reported_by, null: false
      t.text :reason, null: false
      t.timestamps
    end
  end
end
