module Api
  module V1
    module Coach
      # The price rises the coach has told students of that haven't started, and calling one off
      # (Prices::Planned).
      class PriceChangesController < CoachController
        rescue_from ::Requests::Refused do |e|
          e.code == "not_found" ? render_error(:not_found, e.code, e.message) : render_error(e.http_status, e.code, e.message)
        end

        # GET /api/v1/coach/price_changes
        def index
          render json: planned.call
        end

        # DELETE /api/v1/coach/price_changes/:id
        def destroy
          render json: planned.cancel!(params[:id])
        end

        private

        def planned = ::Prices::Planned.new(coach_profile, now: Time.current)
      end
    end
  end
end
