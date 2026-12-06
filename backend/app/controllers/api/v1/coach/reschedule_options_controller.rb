module Api
  module V1
    module Coach
      # The reschedule picker for one of the coach's lessons. Another coach's lesson, or an id that is
      # no lesson, is not found.
      class RescheduleOptionsController < CoachController
        DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

        def show
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          render json: ::Coach::RescheduleOptions.new(coach_profile, lesson, from: from_param, scope: params[:scope].to_s,
                                                                             now: Time.current).call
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
      end
    end
  end
end
