module ApplicationCable
  # The live connection (spec, "Chat, 8 Dec 2026": an open chat hears of a new message at once).
  # It is opened with a ticket from POST /api/v1/live_ticket and nothing else: a web socket can't
  # carry the API's Authorization header, and the browser's cookies are never looked at, so another
  # site can't open one in a visitor's name.
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      @sign_in = Chat::Live.sign_in_of(request.params[:ticket])
      self.current_user = Chat::Live.user_in(@sign_in) || reject_unauthorized_connection
    end

    # Asked once a minute by an open chat (ChatChannel). Signing out, a new password and an account
    # switched off close the connection at once (Chat::Live); a sign-in whose 30 days run out only
    # shows here.
    def close_if_signed_out
      close(reason: "unauthorized", reconnect: false) unless Chat::Live.user_in(@sign_in)
    end
  end
end
