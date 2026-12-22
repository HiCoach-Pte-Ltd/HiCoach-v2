module Chat
  # Tells the screens that have a chat open that something changed (spec, "Chat, 8 Dec 2026"). A
  # signal says what happened and whose doing it was ("coach", "student" or "staff"), never the
  # message itself: the screen asks the API for the chat again, which checks who is asking.
  module Live
    TICKET_PURPOSE = :live
    # Long enough to open the connection with; a ticket is useless after.
    TICKET_LIFE = 1.minute

    # What a signed-in login opens the live connection with. It carries the sign-in it was made in
    # (Identity::Access.stamp).
    def self.ticket_for(user) = verifier.generate([ user.id, Identity::Access.stamp(user) ], purpose: TICKET_PURPOSE, expires_in: TICKET_LIFE)

    # The login a ticket was given to; nil for one that is made up or past its time, or whose account
    # has been switched off since (Identity::Access), even if it is switched on again by now.
    def self.user_for(ticket)
      id, stamp = verifier.verified(ticket.to_s, purpose: TICKET_PURPOSE)
      user = id && User.find_by(id: id)
      user unless user.nil? || Identity::Access.refused?(user) || Identity::Access.stamp(user) != stamp
    end

    def self.verifier = Rails.application.message_verifier("chat_live")

    # Closes every live connection a login has open, when its account is switched off or its password is
    # reset. The app is told not to connect again by itself: a new ticket would be refused.
    def self.cut(user) = ActionCable.server.remote_connections.where(current_user: user).disconnect(reconnect: false)

    # Its coach, or the person the coach chats with.
    def self.listener?(user, conversation)
      conversation.person_id == user.id || conversation.coach_profile.user_id == user.id
    end

    def self.message(conversation, message) = signal(conversation, event: "message", by: message.sent_by)

    # by has read the chat: "Seen" may now show on the other side.
    def self.read(conversation, by:) = signal(conversation, event: "read", by: by)

    # by has blocked or unblocked the other: the box to write in goes or comes back.
    def self.blocked(conversation, by:) = signal(conversation, event: "block", by: by)

    # A lesson card was answered or has closed: "Confirm" and "Waiting for Lisa to confirm" go, on both
    # sides. Nothing for a lesson link that was never sent in a chat.
    def self.card(link)
      Conversation.where(id: Message.where(lesson_link: link).select(:conversation_id)).find_each do |conversation|
        signal(conversation, event: "card")
      end
    end

    # Sent once everything around it is saved (a lesson card is made in one go with its lesson), so
    # the screen that asks for the chat finds it. A signal that can't be sent loses nothing: the
    # message is saved, and the screen shows it the next time it asks.
    def self.signal(conversation, **data)
      ActiveRecord.after_all_transactions_commit { send_now(conversation, data) }
    end

    def self.send_now(conversation, data)
      ChatChannel.broadcast_to(conversation, data)
    rescue StandardError => e
      Rails.logger.warn("Chat::Live: signal not sent for conversation #{conversation.id}: #{e.class}")
    end
    private_class_method :signal, :send_now
  end
end
