module Api
  module V1
    module Coach
      # The sports the coach teaches and their rates, and adding a sport (Coach::Sports). An id that
      # isn't one of the coach's sports is not found.
      class SportsController < CoachController
        rescue_from ::Requests::Refused do |e|
          e.code == "not_found" ? render_error(:not_found, e.code, e.message) : render_error(e.http_status, e.code, e.message)
        end

        # GET /api/v1/coach/sports
        def index
          render json: sports.call
        end

        # POST /api/v1/coach/sports {sport_id} or {name}
        def create
          render json: sports.add!(sport_id: params[:sport_id], name: params[:name]), status: :created
        end

        # PATCH /api/v1/coach/sports/:id {hourly_rate_cents}
        def update
          render json: sports.set_rate!(params[:id], params.require(:hourly_rate_cents))
        end

        # DELETE /api/v1/coach/sports/:id
        def destroy
          render json: sports.remove!(params[:id])
        end

        private

        def sports = ::Coach::Sports.new(coach_profile)
      end
    end
  end
end
