module Api
  module V1
    module Coach
      # The coach proposes a new time for one of their lessons, or a change to its series from it (scope
      # until, with until_on, or all_later, with weeks); the student answers it. For this lesson only, the
      # coach may send several times (times: [ISO 8601, ...]) instead of starts_at. Another coach's lesson,
      # or an id that is no lesson, is not found.
      class LessonRescheduleRequestsController < CoachController
        def create
          lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          now = Time.current
          asked = { times: times_sent? ? times_param : [ starts_at_param ], scope: params[:scope].to_s, until_on: until_on_param, weeks: weeks_param }
          once(done: -> { sent_again.proposal?(lesson, **asked) }) { ::Reschedules::Propose.new(coach_profile, lesson, **asked, now: now).call }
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

        def times_sent? = params.key?(:times)

        # The several times sent, each read like starts_at (nil for one that can't be read); nil when
        # times wasn't sent, [] when it isn't a list (the service refuses both nil entries and []).
        def times_param
          return unless times_sent?

          value = params[:times]
          return [] unless value.is_a?(Array)

          value.map { |text| (Time.zone.iso8601(text) rescue nil) if text.is_a?(String) }
        end

        # nil when absent or not a YYYY-MM-DD date (the service refuses it as invalid_date).
        def until_on_param
          value = params[:until_on]
          (Date.iso8601(value) rescue nil) if value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        end

        # The weeks' choices as plain hashes ({date, choice, starts_at}); anything else is passed on as
        # it is, for the service to refuse.
        def weeks_param
          value = params[:weeks]
          return [] if value.nil?
          return value unless value.is_a?(Array)

          value.map do |entry|
            next entry unless entry.is_a?(ActionController::Parameters)

            entry.permit(:date, :choice, :starts_at).to_h.symbolize_keys
          end
        end
      end
    end
  end
end
