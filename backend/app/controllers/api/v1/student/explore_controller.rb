module Api
  module V1
    module Student
      # Find a coach in the app (slice 11, piece 8): what hicoach.app/explore shows (Web::ExploreController), for
      # the signed-in login, with its favourites and hearts. Any signed-in login may ask, as for every student
      # address: a coach sees the list, with no heart on their own card, as on hicoach.app.
      class ExploreController < StudentController
        # GET /api/v1/student/explore?sport=tennis&tags[]=kid_friendly&area=tampines&page=2
        def show
          render json: ::Student::App::FindCoach.new(current_user, sport: params[:sport], tags: params[:tags], area: params[:area],
                                                                   page: page, now: Time.current).call
        end

        private

        # Only a plain number counts; "page[]=2" or "page[a]=2" is the first page, not an error.
        def page
          params[:page].is_a?(String) ? params[:page] : nil
        end
      end
    end
  end
end
