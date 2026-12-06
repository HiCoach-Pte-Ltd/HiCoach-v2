module Api
  module V1
    module Coach
      # The coach proposes a new time for one of their lessons; the student answers it. Another
      # coach's lesson, or an id that is no lesson, is not found.
      class LessonRescheduleRequestsController < CoachController
        def create
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          ::Reschedules::Propose.new(coach_profile, lesson, starts_at: starts_at_param, scope: params[:scope].to_s, now: now).call
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload, now: now).call, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # The new start, ISO 8601, read as Singapore time when it has no offset; nil when it can't be read
        # (the service refuses it as slot_not_offered).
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
