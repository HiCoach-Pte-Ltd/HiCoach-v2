module Api
  module V1
    module Coach
      # The coach skips future weeks of a series: dates, a list of the weeks' usual dates, or date for
      # one, with what was shown for each. Another coach's series, or an id that is no series, is not found.
      class SkippedWeeksController < CoachController
        def create
          series = RecurringSeries.find_by(id: params[:series_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("series_not_found")) unless series

          skipped = nil
          answer = once(done: -> { skipped = sent_again.skipped_weeks(series, dates) }) do
            ::Coach::SeriesWeekSkip.new(coach_profile, series, dates: dates, shown: shown, now: Time.current).call
          end
          render json: answer || skipped, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # Each date's "shown", in the order of dates; nil from an older app.
        def shown
          params[:shown] if params[:shown].is_a?(Array) && params[:shown].all?(String)
        end

        def dates
          return params.require(:date) unless params.key?(:dates)

          list = params[:dates]
          raise ActionController::ParameterMissing, :dates unless list.is_a?(Array) && list.any? && list.all? { _1.is_a?(String) }

          list
        end
      end
    end
  end
end
