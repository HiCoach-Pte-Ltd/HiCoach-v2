# A push that stopped being useful before it could go isn't sent, and its row says so (Push.send_now).
class LetPushMessagesExpire < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :push_messages, "outcome IN ('sent', 'recorded_only', 'failed')", name: "push_messages_outcome"
    add_check_constraint :push_messages, "outcome IN ('sent', 'recorded_only', 'expired', 'failed')", name: "push_messages_outcome"
  end
end
