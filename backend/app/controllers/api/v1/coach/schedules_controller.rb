module Api
  module V1
    module Coach
      class SchedulesController < CoachController
        DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

        def show
          render json: ::Coach::Schedule.new(coach_profile, from: date_param(:from), to: date_param(:to)).call
        rescue ::Coach::Schedule::InvalidRange => e
          render_error :unprocessable_entity, e.code, e.code == "range_too_long" ? "Ask for 42 days or fewer." : "Use dates like 2026-12-07, with to on or after from."
        end

        private

        # nil when the parameter is absent; a bad value is an invalid_date error.
        def date_param(name)
          value = params[name]
          return if value.blank?
          raise ::Coach::Schedule::InvalidRange, "invalid_date" unless value.is_a?(String) && value.match?(DATE_FORMAT)

          Date.iso8601(value)
        rescue Date::Error
          raise ::Coach::Schedule::InvalidRange, "invalid_date"
        end
      end
    end
  end
end
