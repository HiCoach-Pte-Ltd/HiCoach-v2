module Api
  module V1
    module Coach
      # The coach's weekly hours (Coach::WeeklyHours).
      class WeeklyHoursController < CoachController
        # GET /api/v1/coach/weekly_hours
        def show
          render json: hours.call
        end

        # PUT /api/v1/coach/weekly_hours {days: [{weekday, blocks: [{starts, ends}]}], changed: [1, 3]}: replaces the week, or the
        # days in changed.
        def update
          render json: hours.replace!(params[:days], changed: params[:changed])
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def hours = ::Coach::WeeklyHours.new(coach_profile)
      end
    end
  end
end
