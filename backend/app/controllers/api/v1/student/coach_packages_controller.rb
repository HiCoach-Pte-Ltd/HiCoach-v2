module Api
  module V1
    module Student
      # Buying a package from a coach's booking screen in the app (spec, "Buying a package from the coach's booking
      # page"): the coach's packages on offer and picking one, the same service and sentences as
      # hicoach.app/daniel-reyes/packages (Web::BookingPagesController#packages). Picking answers the code of a
      # package link of the login's own, which the app's package screen opens and buys through
      # (PackageLinksController). The coach is found as the booking screen finds them.
      class CoachPackagesController < StudentController
        before_action :find_coach

        # GET /api/v1/student/coaches/:slug/packages
        def index
          render json: ::Student::App::Booking.packages(offered)
        end

        # POST /api/v1/student/coaches/:slug/packages/:id/pick
        def pick
          render json: { code: offered.link_for(params[:id]).display_code }
        rescue ::Requests::Refused => e
          render json: { error: { code: e.code, message: e.message } }, status: e.http_status
        end

        private

        def find_coach
          @coach = CoachProfile.find_by(slug: params[:coach_slug]) || CoachProfileOldSlug.find_by(slug: params[:coach_slug])&.coach_profile
          not_found("coach_not_found") if @coach.nil? || @coach.user_id == current_user.id || !::Identity::Access.bookable?(@coach)
        end

        def offered = @offered ||= ::PackageLinks::Offered.new(@coach, current_user, now: Time.current)
      end
    end
  end
end
