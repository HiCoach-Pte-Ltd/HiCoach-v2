module Api
  module V1
    module Student
      # The heart in the app (slice 11, piece 7): the same services as hicoach.app's (Web::FavouritesController).
      # Every call acts on the signed-in login's own favourites; there is no favourite id to send. Each answers
      # the coach's state after it, { "favourite": true, "heart_label": "Remove Daniel Reyes from your favourites" },
      # and the same request twice gives the same answer.
      class FavouritesController < StudentController
        before_action :find_coach

        # PUT /api/v1/student/coaches/:slug/favourite: keeps the coach (Favourites::Add). 404 not_found for a coach
        # who isn't there, can't be booked (no rate or weekly hours), is switched off or is the login's own.
        def update
          ::Favourites::Add.call(user: current_user, coach: @coach)
          render json: state(true)
        rescue ::Favourites::Add::Gone
          not_found("coach_not_found")
        end

        # DELETE /api/v1/student/coaches/:slug/favourite: takes the coach out (Favourites::Remove). Works for any
        # coach there is, switched off or not; 404 only for an address no coach has.
        def destroy
          ::Favourites::Remove.call(user: current_user, coach: @coach)
          render json: state(false)
        end

        private

        # The heart's state and its name for a screen reader, as the booking screen's coach has them.
        def state(on) = { favourite: on, heart_label: ::Favourites.heart_label(@coach.user.name, on) }

        def find_coach
          @coach = CoachProfile.includes(:user).find_by(slug: params[:coach_slug].to_s)
          not_found("coach_not_found") unless @coach
        end
      end
    end
  end
end
