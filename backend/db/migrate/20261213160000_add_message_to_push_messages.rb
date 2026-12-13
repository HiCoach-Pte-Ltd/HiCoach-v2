# A push of a chat message (slice 8, piece 5b) is no notice: its row in the push log names the message
# instead, and goes with it, as a notice's row goes with its notice.
class AddMessageToPushMessages < ActiveRecord::Migration[8.1]
  def change
    add_reference :push_messages, :message, type: :uuid, foreign_key: { on_delete: :cascade }
  end
end
