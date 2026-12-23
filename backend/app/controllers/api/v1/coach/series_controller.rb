module Api
  module V1
    module Coach
      # The coach accepts or declines a series request. Another coach's series, or an id that is no
      # series, is not found; a series that isn't waiting for the coach is refused (409 not_waiting),
      # unless the coach gave this same answer already.
      class SeriesController < CoachController
        before_action :find_series

        def accept
          now = Time.current
          result = once(done: -> { sent_again.series?(@series, accept: true) }) do
            ::Requests::AcceptSeries.new(coach_profile, @series, now: now).call
          end || sent_again.series_accepted(@series, now: now)
          render_requests_after_answer(result.declined_names, skipped_dates: result.skipped_dates, ends_line: ends_line(result))
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        def decline
          once(done: -> { sent_again.series?(@series, accept: false) }) do
            ::Requests::DeclineSeries.new(coach_profile, @series, now: Time.current).call
          end
          render_requests_after_answer([], skipped_dates: [], ends_line: nil)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # For a series that stops where a weekly class starts: "Marcus's weekly lesson runs from Wed
        # 16 Dec to Wed 24 Feb, 11 lessons. It stops there because your weekly class Beginners'
        # clinic has this time from Wed 3 Mar." Else nil.
        def ends_line(result)
          return unless result.ending

          Copy.series_ends("#{Copy.first_name(result.series.learner.name).upcase_first}'s weekly lesson", result.ending)
        end

        def find_series
          @series = RecurringSeries.find_by(id: params[:id], coach_profile: coach_profile)
          render_error(:not_found, "not_found", Copy.refusal("request_not_found")) unless @series
        end
      end
    end
  end
end
