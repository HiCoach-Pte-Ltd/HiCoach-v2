module Api
  module V1
    module Coach
      # The coach accepts or declines a series request. Another coach's series, or an id that is no
      # series, is not found; a series that isn't waiting for the coach is refused (409 not_waiting).
      class SeriesController < CoachController
        before_action :find_series

        def accept
          result = ::Requests::AcceptSeries.new(coach_profile, @series, now: Time.current).call
          render_requests_after_answer(result.declined_names, skipped_dates: result.skipped_dates)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        def decline
          ::Requests::DeclineSeries.new(coach_profile, @series, now: Time.current).call
          render_requests_after_answer([], skipped_dates: [])
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def find_series
          @series = RecurringSeries.find_by(id: params[:id], coach_profile: coach_profile)
          render_error(:not_found, "not_found", Copy.refusal("request_not_found")) unless @series
        end
      end
    end
  end
end
