module Chat
  # Tells the screens that have a chat open that something changed (spec, "Chat, 8 Dec 2026"). A
  # signal says what happened and whose doing it was ("coach", "student" or "staff"), never the
  # message itself: the screen asks the API for the chat again, which checks who is asking.
  module Live
    TICKET_PURPOSE = :live
    # Long enough to open the connection with; a ticket is useless after.
    TICKET_LIFE = 1.minute

    # What a signed-in login opens the live connection with. It carries the sign-in it was made in:
    # sign_in is the app's (an AllowlistedJwt), and browser the session of a page on hicoach.app.
    def self.ticket_for(user, sign_in: nil, browser: nil)
      carried = [ user.id, sign_in&.id, *marks(user), *(EndedWebSignIn.mark(browser) if browser) ]
      verifier.generate(carried, purpose: TICKET_PURPOSE, expires_in: TICKET_LIFE)
    end

    # What a ticket carries; nil for one that is made up or past its time.
    def self.sign_in_of(ticket) = verifier.verified(ticket.to_s, purpose: TICKET_PURPOSE)

    # The login of a ticket's sign-in, while that sign-in stands. nil once the app or the browser signed out,
    # the app's 30 days ran out, the password was changed, or the account was switched off, even if it is switched on
    # again by now.
    def self.user_in(sign_in)
      id, app_sign_in_id, stamp, salt, browser = sign_in
      user = id && User.find_by(id: id)
      return if user.nil? || Identity::Access.refused?(user) || marks(user) != [ stamp, salt ]
      return if app_sign_in_id && !user.allowlisted_jwts.where("exp > ?", Time.current).exists?(id: app_sign_in_id)
      return if browser && EndedWebSignIn.exists?(sign_in: browser)

      user
    end

    def self.user_for(ticket) = user_in(sign_in_of(ticket))

    # These change when every sign-in of the login ends (Web::BaseController#current_user looks at the
    # same two). The ticket can be read by whoever holds it, so the password's salt goes in as a digest.
    def self.marks(user) = [ Identity::Access.stamp(user), Digest::SHA256.hexdigest(user.authenticatable_salt.to_s) ]

    def self.verifier = Rails.application.message_verifier("chat_live")
    private_class_method :marks, :verifier

    # Closes every live connection a login has open, when its account is switched off or its password is
    # reset. The app is told not to connect again by itself: a new ticket would be refused.
    def self.cut(user) = connections(user).disconnect(reconnect: false)

    # One of a login's sign-ins ended by signing out. All its live connections are closed, as they are
    # found by the login only; the sign-ins that still stand connect again in a few seconds, with a new
    # ticket. Signing out stands whatever happens here: a connection left open ends at its next check
    # (ApplicationCable::Connection#close_if_signed_out).
    def self.signed_out(user)
      connections(user).disconnect(reconnect: true)
    rescue StandardError => e
      Rails.error.report(e, handled: true)
    end

    def self.connections(user) = ActionCable.server.remote_connections.where(current_user: user)
    private_class_method :connections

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
