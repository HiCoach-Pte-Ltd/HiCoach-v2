module Api
  module V1
    module Coach
      # The coach skips one future week of a series. Another coach's series, or an id that is no
      # series, is not found.
      class SkippedWeeksController < CoachController
        def create
          series = RecurringSeries.find_by(id: params[:series_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("series_not_found")) unless series

          render json: ::Coach::SeriesWeekSkip.new(coach_profile, series, date: params.require(:date), now: Time.current).call,
                 status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
