module Api
  module V1
    # POST /api/v1/live_ticket: a ticket to open the live connection with (wss://<this server>/cable?ticket=...).
    # It works for a minute; the app asks for a new one each time it connects.
    class LiveTicketsController < BaseController
      before_action :authenticate_user!

      def create
        render json: { ticket: ::Chat::Live.ticket_for(current_user), expires_in: ::Chat::Live::TICKET_LIFE.to_i }
      end
    end
  end
end
