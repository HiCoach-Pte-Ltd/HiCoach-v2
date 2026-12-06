module Api
  module V1
    module Coach
      # Another time for one later week of a series change from one of the coach's lessons: scope
      # (until, with until_on, or all_later), date (the week's usual date) and starts_at (the new time
      # chosen for the lesson). Another coach's lesson,
      # or an id that is no lesson, is not found.
      class WeekOptionsController < CoachController
        DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

        def show
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          render json: ::Coach::TakenWeekOptions.new(coach_profile, lesson, date: date_param, starts_at: starts_at_param, scope: params[:scope].to_s,
                                                                         until_on: until_on_param, now: Time.current).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def date_param
          value = params.require(:date)
          date = (Date.iso8601(value) rescue nil) if value.is_a?(String) && value.match?(DATE_FORMAT)
          date || raise(::Requests::Refused.new("invalid_date", Copy.refusal("invalid_date")))
        end

        # nil when absent or not a YYYY-MM-DD date (the service then refuses it as invalid_date).
        def until_on_param
          value = params[:until_on]
          (Date.iso8601(value) rescue nil) if value.is_a?(String) && value.match?(DATE_FORMAT)
        end

        # nil when it can't be read (the service refuses it as slot_not_offered).
        def starts_at_param
          value = params.require(:starts_at)
          Time.zone.iso8601(value) if value.is_a?(String)
        rescue ArgumentError
          nil
        end
      end
    end
  end
end
