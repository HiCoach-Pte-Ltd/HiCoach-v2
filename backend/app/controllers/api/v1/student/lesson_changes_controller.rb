module Api
  module V1
    module Student
      # Changing a lesson from the app (spec, "Student side, 8 Dec 2026"): cancelling, asking to move it,
      # answering the coach's request to move it, and taking a request back. The same services as
      # hicoach.app's pages (Web::HomeController, LessonMovesController, LessonRequestsController), with
      # their sentences. A lesson that is neither the login's nor their child's is "not found". Each write
      # answers with what the website's notice says and the lesson's screen as it now is.
      class LessonChangesController < StudentController
        before_action :find_lesson
        rescue_from ::Requests::Refused, with: :refused

        # GET /api/v1/student/lessons/:id/cancel {scope}
        def cancel_sheet
          ::Lessons::CancelByStudent.check!(@lesson, scope: "this_lesson", now: Time.current)
          scope = params[:scope].presence_in(::Lessons::CancelByStudent::SCOPES)
          scope = nil if scope == "all_later" && !::Lessons::CancelByStudent.series?(@lesson)
          page = ::Student::CancelPage.new(@lesson, scope: scope, now: Time.current, user: current_user)
          render json: ::Student::App::Changes.cancel_sheet(page)
        end

        # POST /api/v1/student/lessons/:id/cancel {scope, note, shown_cost}: the last is the sheet's, as it came.
        def cancel
          lessons = ::Lessons::CancelByStudent.new(current_user, @lesson, scope: params[:scope], note: text_param(:note),
                                                          shown_cost: text_param(:shown_cost), now: Time.current).call
          done ::Student::CancelPage.done_notice(lessons, Copy.first_name(@lesson.coach_profile.user.name), scope: params[:scope],
                                             user: current_user, now: Time.current)
        end

        # GET /api/v1/student/lessons/:id/move {scope, until_on}
        def move_sheet
          ::Reschedules::Ask.check_open!(@lesson, now: Time.current)
          page = ::Student::MovePage.new(@lesson, current_user, scope: params[:scope], until_on: until_on_param, now: Time.current)
          render json: ::Student::App::Changes.move_sheet(page)
        end

        # POST /api/v1/student/lessons/:id/move {times: [ISO 8601], scope, until_on, note, shown}: the last is the sheet's, as it came.
        def move
          ::Reschedules::Ask.new(current_user, @lesson, times: times_param, note: text_param(:note), scope: params[:scope],
                                                        until_on: until_on_param, now: Time.current, shown: text_param(:shown)).call
          done ::Student::MovePage.sent_notice(@lesson)
        end

        # POST /api/v1/student/lessons/:id/take_back {shown}: a booking the coach hasn't answered (for the first lesson
        # of a weekly request, the whole request). shown is the lesson's take_back_shown, as it came.
        def take_back
          series = @lesson.recurring_series
          weekly = series&.status == "waiting_for_coach"
          ::Requests::TakeBack.new(current_user, weekly ? series : @lesson, now: Time.current, shown: text_param(:shown)).call
          done weekly ? ::Student::LessonPage::TAKEN_BACK_NOTICE : ::Student::LessonPage::TAKEN_BACK_HERE
        end

        # POST /api/v1/student/lessons/:id/requests/:request_id/accept {starts_at, shown}: the coach's request. shown is the choice's, as it came.
        def accept
          return unless (request = coach_request)

          starts_at = time_param(params[:starts_at])
          once(done: -> { sent_again.reschedule_answer?(request, accept: true, starts_at: starts_at) }) do
            ::Reschedules::Answer.new(request, by: current_user, accept: true, now: Time.current, starts_at: starts_at,
                                                    shown: text_param(:shown)).call
          end
          done ::Student::RequestCard.accepted_notice(request, @lesson.reload)
        end

        # POST /api/v1/student/lessons/:id/requests/:request_id/decline
        def decline
          return unless (request = coach_request)

          once(done: -> { sent_again.reschedule_answer?(request, accept: false) }) do
            ::Reschedules::Answer.new(request, by: current_user, accept: false, now: Time.current).call
          end
          done ::Student::RequestCard.declined_notice(@lesson.reload)
        end

        # POST /api/v1/student/lessons/:id/requests/:request_id/take_back: the login's, or the other parent's.
        def take_back_request
          request = @lesson.reschedule_requests.where.not(requested_by_id: @lesson.coach_profile.user_id).find_by(id: params[:request_id])
          return not_found("request_not_yours") unless request

          ::Reschedules::TakeBack.new(request, by: current_user, now: Time.current).call
          done ::Student::OwnRequestCard.taken_back_notice(@lesson, own: request.requested_by_id == current_user.id)
        end

        private

        def find_lesson
          @lesson = ::Student::LessonPage.find(current_user, params[:id])
          not_found if @lesson.nil? || @lesson.status == "class_made"
        end

        def coach_request
          @lesson.reschedule_requests.where(requested_by_id: @lesson.coach_profile.user_id).find_by(id: params[:request_id]) || (not_found("request_not_yours") && nil)
        end

        def done(notice)
          lesson = ::Student::LessonPage.find(current_user, @lesson.id)
          page = ::Student::LessonPage.new(lesson, current_user, now: Time.current)
          render json: { notice: notice, lesson: ::Student::App::LessonScreen.new(page, current_user, now: Time.current).call }
        end

        def refused(error) = render_error(error.http_status, error.code, error.message)

        # A Time for each time sent, nil for one that can't be read (Ask refuses it).
        def times_param = Array(params[:times]).first(50).map { time_param(_1) }

        def time_param(value)
          Time.zone.iso8601(value) if value.is_a?(String) && value.present?
        rescue ArgumentError
          nil
        end

        def until_on_param
          value = params[:until_on]
          Date.iso8601(value) if value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        rescue Date::Error
          nil
        end
      end
    end
  end
end
