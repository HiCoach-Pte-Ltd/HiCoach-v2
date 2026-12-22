module Api
  module V1
    # Searching for a lesson's place and saving the one picked (spec, "Lesson places from Google
    # Maps, 8 Dec 2026"). For any signed-in login. Each person may ask 30 times a minute for
    # suggestions and 30 times a minute to save a place, so nobody can run up Google's bill.
    class PlacesController < BaseController
      REQUESTS_A_MINUTE = 30

      include ActionController::RateLimiting

      before_action :authenticate_user!
      before_action :require_places!
      rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { current_user.id }, with: -> { slow_down },
                 store: Rails.cache, only: :index, name: "suggest"
      rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { current_user.id }, with: -> { slow_down },
                 store: Rails.cache, only: :create, name: "pick"

      rescue_from ::Places::Unavailable do |e|
        Rails.error.report(e, handled: true)
        render_error(:service_unavailable, "places_unavailable", Copy.refusal("places_unavailable"))
      end
      rescue_from ::Places::NotFound do
        render_error(:not_found, "not_found", Copy.refusal("place_not_found"))
      end

      # POST /api/v1/places/search {q, session}. GET /api/v1/places?q=&session= is the same, for older apps
      # and for the last places with nothing typed.
      def index
        suggestions = ::Places.suggest(params[:q], session: params[:session])
        # ticket: what a student's booking sends back for the suggestion picked (Places::Ticket).
        render json: { suggestions: suggestions.map { _1.to_h.merge(ticket: ::Places::Ticket.for(_1)) }, recent: ::Places::Recent.call(current_user.coach_profile),
                       credit: ::Places::CREDIT, min_letters: ::Places::MIN_LETTERS }
      end

      # POST /api/v1/places {google_place_id, session}
      def create
        place = ::Places.pick(params.require(:google_place_id), session: params[:session])
        render json: { place: { id: place.id, address: place.address } }
      end

      private

      def require_places!
        render_error(:service_unavailable, "places_unavailable", Copy.refusal("places_unavailable")) unless ::Places.on?
      end

      def slow_down
        render_error(:too_many_requests, "slow_down", Copy.refusal("places_slow_down"))
      end
    end
  end
end
