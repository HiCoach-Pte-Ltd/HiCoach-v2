module Api
  module V1
    module Coach
      # The coach sets a holiday for whole Singapore days, after reviewing it. Dates are "YYYY-MM-DD".
      class HolidaysController < CoachController
        DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

        # GET /api/v1/coach/holidays/preview?starts_on=2026-12-24&ends_on=2026-12-27
        def preview
          render json: ::Coach::HolidayPreview.new(coach_profile, **dates, now: Time.current).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/holidays {starts_on, ends_on}
        def create
          render json: ::Holidays::Set.new(coach_profile, **dates, now: Time.current).call, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def dates
          { starts_on: parse(params.require(:starts_on)), ends_on: parse(params.require(:ends_on)) }
        end

        def parse(text)
          raise ArgumentError unless text.is_a?(String) && text.match?(DATE_FORMAT)

          Date.iso8601(text)
        rescue ArgumentError
          raise ::Requests::Refused.new("invalid_date", Copy.refusal("holiday_date"))
        end
      end
    end
  end
end
