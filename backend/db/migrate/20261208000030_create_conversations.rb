# Chat (spec, "Chat, 8 Dec 2026"): one conversation for each coach and person (the one who books and
# pays), and its messages. A message is text from the coach, the student or HiCoach staff.
#
# waiting_since is the time of the student's first message the coach hasn't answered yet (null when
# nothing waits). The coach's reply clears it and keeps, on the reply, how long the student waited
# (reply_seconds, with the hours from 10 pm to 10 am left out): the coach's response time is worked
# out from those. A conversation still waiting after 24 hours is on the admin panel's list.
class CreateConversations < ActiveRecord::Migration[8.1]
  def change
    create_table :conversations, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true, index: false
      t.references :person, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :last_message_at
      t.datetime :coach_read_at
      t.datetime :person_read_at
      t.datetime :waiting_since
      t.timestamps
    end
    add_index :conversations, %i[coach_profile_id person_id], unique: true
    add_index :conversations, %i[coach_profile_id last_message_at]
    add_index :conversations, :waiting_since

    create_table :messages, id: :uuid do |t|
      t.references :conversation, type: :uuid, null: false, foreign_key: true, index: false
      t.string :sent_by, null: false
      t.references :sender, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false
      t.integer :reply_seconds
      t.timestamps
    end
    add_index :messages, %i[conversation_id created_at]
  end
end
