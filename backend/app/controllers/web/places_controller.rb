module Web
  # Place search for the student's pages (spec, "Lesson places from Google Maps, 8 Dec 2026"):
  # Google's suggestions for what a signed-in person typed, each with a ticket the page sends back
  # when that one is picked (Places::Ticket). What was typed travels in the request's body, not its
  # address, so a home address doesn't end up in a log. Each person may ask 30 times a minute, so
  # nobody can run up Google's bill.
  class PlacesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { session[:user_id] || request.remote_ip },
               with: -> { refuse(:too_many_requests, "places_slow_down") }

    # POST /account/places {q, session}
    def index
      return refuse(:unauthorized, "places_sign_in") unless current_user
      return refuse(:service_unavailable, "places_unavailable") unless ::Places.on?

      suggestions = ::Places.suggest(params[:q], session: params[:session])
      render json: { suggestions: suggestions.map { suggestion_json(_1) }, credit: ::Places::CREDIT }
    rescue ::Places::Unavailable => e
      Rails.error.report(e, handled: true)
      refuse(:service_unavailable, "places_unavailable")
    end

    private

    def suggestion_json(suggestion)
      { name: suggestion.name, address: suggestion.address, ticket: ::Places::Ticket.for(suggestion) }
    end

    def refuse(status, code)
      render json: { error: { code: code, message: Copy.refusal(code) } }, status: status
    end
  end
end
