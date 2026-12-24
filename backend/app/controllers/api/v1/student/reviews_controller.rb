module Api
  module V1
    module Student
      # Rating a coach from the app (slice 11, piece 6a): the same services and words as hicoach.app's page
      # (Web::ReviewsController). Every call acts on the signed-in login's own review of the coach; there is
      # no review id to send. A coach who isn't there, or whose account is switched off, is "not found", as
      # the booking endpoints have it, except that a review of them can still be deleted.
      class ReviewsController < StudentController
        before_action :find_coach

        # GET /api/v1/student/coaches/:slug/review: the rate screen.
        def show
          render json: screen
        end

        # PUT /api/v1/student/coaches/:slug/review {stars, words, anonymous, changed}: makes or changes the review
        # (Reviews::Write). Anonymous left out keeps it as it was; with changed (["stars", "words", "anonymous"]), all
        # it doesn't name is kept. The same request twice keeps one review. 409 review_not_allowed before a lesson has
        # been taught; 422 review_stars and review_words.
        def update
          written = ::Reviews::Write.call(author: current_user, coach: @coach, stars: params[:stars], words: params[:words],
                                          anonymous: params[:anonymous], changed: params[:changed], now: Time.current)
          render json: { notice: ::Student::ReviewPage.saved_notice(written, @coach), screen: screen }
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # DELETE /api/v1/student/coaches/:slug/review: deletes it (Reviews::Delete); sent again, the same answer.
        # screen is null once the coach's account is switched off, as hicoach.app then goes back to Home.
        def destroy
          ::Reviews::Delete.call(author: current_user, coach: @coach)
          render json: { notice: ::Student::ReviewPage.deleted_notice(@coach), screen: (screen if ::Identity::Access.bookable?(@coach)) }
        end

        # GET /api/v1/student/coaches/:slug/reviews {page}: every review that shows, the last changed first, 20 a page.
        def index
          render json: ::Student::App::ReviewScreen.all(::Student::ReviewsPage.new(@coach, current_user, page: params[:page], now: Time.current))
        end

        # POST /api/v1/student/coaches/:slug/reviews/:id/report {reason}: asks HiCoach to look at the review
        # (Reviews::Report), with a reason if the person wants. Sent again, it answers the same report. 404 for a
        # review of another coach and for the person's own. 422 review_reason over 300 characters.
        def report
          review = Review.find_by(id: params[:id], coach_profile_id: @coach.id)
          reports = ::Student::Reports.new(@coach, current_user)
          return not_found("review_not_found") unless review && reports.review_state(review.id) != :own

          reported = ::Reviews::Report.call(review: review, reporter: current_user, reason: params[:reason], now: Time.current)
          render json: { line: reported.line, reported_line: ::Student::Reports::REVIEW_REPORTED }
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def find_coach
          slug = params[:coach_slug].to_s
          @coach = action_name == "destroy" ? CoachProfile.includes(:user).find_by(slug: slug) : ::Student::ReviewPage.coach(slug)
          not_found("coach_not_found") unless @coach
        end

        def screen = ::Student::App::ReviewScreen.call(::Student::ReviewPage.new(current_user, @coach, now: Time.current))
      end
    end
  end
end
