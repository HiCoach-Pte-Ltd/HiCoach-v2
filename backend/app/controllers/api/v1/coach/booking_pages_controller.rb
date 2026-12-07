module Api
  module V1
    module Coach
      # The coach's booking page address, and changing it.
      class BookingPagesController < CoachController
        # GET /api/v1/coach/booking_page
        def show
          render json: ::Coach::BookingPage.new(coach_profile).call
        end

        # PATCH /api/v1/coach/booking_page {slug}
        def update
          render json: ::Coach::BookingPage.new(coach_profile).change!(params.require(:slug))
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
