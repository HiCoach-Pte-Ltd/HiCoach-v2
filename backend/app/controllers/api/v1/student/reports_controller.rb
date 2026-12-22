module Api
  module V1
    module Student
      # Reporting a coach's profile from the app, with the same service and words as hicoach.app's page
      # (Web::ReportsController). A review is reported through ReviewsController#report.
      class ReportsController < StudentController
        # POST /api/v1/student/coaches/:slug/report {reason}: asks HiCoach to look at the profile
        # (ProfileReports). Sent again, it keeps the first. 404 for a coach who isn't there and for the person's
        # own profile. 422 invalid_report without a reason, or over 500 characters.
        def create
          coach = ::Student::ReviewPage.coach(params[:coach_slug])
          return not_found("coach_not_found") if coach.nil? || ::Student::Reports.new(coach, current_user).own_profile?

          line = ::ProfileReports.call(coach: coach, reporter: current_user, reason: params[:reason], now: Time.current)
          render json: { line: line, reported_line: ::Student::Reports::PROFILE_REPORTED }
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
