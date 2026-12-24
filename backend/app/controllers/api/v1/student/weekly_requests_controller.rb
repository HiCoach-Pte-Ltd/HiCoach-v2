module Api
  module V1
    module Student
      # A weekly request's own page and taking it back (spec, "Student side": taking back a booking, 9 Dec 2026),
      # the same services and sentences as hicoach.app's /home/requests/:id. A request that is neither the login's
      # nor their child's is "not found", the same as one that doesn't exist, and so is one that became a group class.
      class WeeklyRequestsController < StudentController
        before_action :find_series
        rescue_from ::Requests::Refused, with: :refused

        # GET /api/v1/student/weekly_requests/:id
        def show = render(json: screen)

        # POST /api/v1/student/weekly_requests/:id/take_back
        def take_back
          ::Requests::TakeBack.new(current_user, @series, now: Time.current).call
          @series = ::Student::WeeklyRequestPage.find(current_user, @series.id)
          render json: { notice: ::Student::LessonPage::TAKEN_BACK_NOTICE, weekly_request: screen }
        end

        private

        def find_series
          @series = ::Student::WeeklyRequestPage.find(current_user, params[:id])
          not_found("request_not_yours") if @series.nil? || @series.status == "class_made"
        end

        def screen = ::Student::App::WeeklyRequestScreen.new(::Student::WeeklyRequestPage.new(@series, current_user), current_user).call

        def refused(error) = render_error(error.http_status, error.code, error.message)
      end
    end
  end
end
