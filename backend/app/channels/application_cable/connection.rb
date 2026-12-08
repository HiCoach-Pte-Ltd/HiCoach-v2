module ApplicationCable
  # The live connection (spec, "Chat, 8 Dec 2026": an open chat hears of a new message at once).
  # It is opened with a ticket from POST /api/v1/live_ticket and nothing else: a web socket can't
  # carry the API's Authorization header, and the browser's cookies are never looked at, so another
  # site can't open one in a visitor's name.
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      self.current_user = Chat::Live.user_for(request.params[:ticket]) || reject_unauthorized_connection
    end
  end
end
