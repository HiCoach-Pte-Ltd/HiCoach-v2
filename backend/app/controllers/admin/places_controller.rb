module Admin
  # Place search for staff changing a lesson's place (Admin::ChangeLesson): Google's suggestions for
  # what was typed, each with a ticket the form sends back, as on the student pages
  # (Web::PlacesController). What was typed travels in the body, not the address.
  class PlacesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { session[:staff_user_id] || request.remote_ip },
               with: -> { refuse(:too_many_requests, "places_slow_down") }

    # POST /places {q, session}
    def create
      return refuse(:service_unavailable, "places_unavailable") unless ::Places.on?

      suggestions = ::Places.suggest(params[:q], session: params[:session])
      render json: { suggestions: suggestions.map { { name: _1.name, address: _1.address, ticket: ::Places::Ticket.for(_1) } },
                     credit: ::Places::CREDIT }
    rescue ::Places::Unavailable => e
      Rails.error.report(e, handled: true)
      refuse(:service_unavailable, "places_unavailable")
    end

    private

    def refuse(status, code)
      render json: { error: { code: code, message: Copy.refusal(code) } }, status: status
    end
  end
end
