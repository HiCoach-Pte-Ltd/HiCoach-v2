module Api
  module V1
    module Coach
      # The reviews about the coach signing in (spec, "Find a coach, 14 Dec 2026"; slice 11, pieces 5a and
      # 6b). Another coach's review, or an id that is no review, is not found.
      class ReviewsController < CoachController
        NOT_FOUND = "That review isn't one about you.".freeze

        # GET /api/v1/coach/reviews {page}: the Reviews screen (Coach::ReviewsScreen), 20 a page.
        def index
          render json: ::Coach::ReviewsScreen.new(coach_profile, page: params[:page], now: Time.current).call
        end

        # POST /api/v1/coach/reviews/:id/report {reason}: asks HiCoach to look at the review (Reviews::Report).
        # Sent again, it answers the same report. report is what the review now shows in place of the Report
        # button. A review staff already hid answers the same, with no id, so only staff see that it was hidden.
        # 422 review_reason for a reason over 300 characters.
        def report
          review = Review.find_by(id: params[:id], coach_profile_id: coach_profile.id)
          return render_error(:not_found, "not_found", NOT_FOUND) unless review

          reported = ::Reviews::Report.call(review: review, coach: coach_profile, reason: text_param(:reason), now: Time.current)
          render json: { line: reported.line, report: ::Coach::ReviewsScreen::REPORTED }
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
