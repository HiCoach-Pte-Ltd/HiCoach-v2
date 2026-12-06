module Api
  module V1
    module Coach
      # The reschedule picker for one of the coach's lessons: this lesson only, or a series change
      # (scope until, with until_on, or all_later). Another coach's lesson, or an id that is no lesson,
      # is not found.
      class RescheduleOptionsController < CoachController
        DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

        def show
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          scope = params[:scope].to_s
          options =
            if ::Coach::SeriesChangeOptions::SCOPES.include?(scope)
              ::Coach::SeriesChangeOptions.new(coach_profile, lesson, scope: scope, until_on: until_on_param, from: from_param, now: Time.current)
            else
              ::Coach::RescheduleOptions.new(coach_profile, lesson, from: from_param, scope: scope, now: Time.current)
            end
          render json: options.call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # nil when absent; a value that is no YYYY-MM-DD date is invalid_date.
        def from_param
          value = params[:from]
          return if value.blank?

          date = (Date.iso8601(value) rescue nil) if value.is_a?(String) && value.match?(DATE_FORMAT)
          date || raise(::Requests::Refused.new("invalid_date", Copy.refusal("picker_date")))
        end

        # nil when absent or not a YYYY-MM-DD date (the service then refuses it as invalid_date).
        def until_on_param
          value = params[:until_on]
          (Date.iso8601(value) rescue nil) if value.is_a?(String) && value.match?(DATE_FORMAT)
        end
      end
    end
  end
end
