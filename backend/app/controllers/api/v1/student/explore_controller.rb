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
                                                                   page: params[:page], now: Time.current).call
        end
      end
    end
  end
end
