module Api
  module V1
    module Coach
      # A review about the coach signing in (spec, "Find a coach, 14 Dec 2026"). Another coach's review, or
      # an id that is no review, is not found. The coach's list of reviews is slice 11's piece 6.
      class ReviewsController < CoachController
        NOT_FOUND = "That review isn't one about you.".freeze

        # POST /api/v1/coach/reviews/:id/report {reason}: asks HiCoach to look at the review (Reviews::Report).
        # Sent again, it answers the same report. 422 review_reason for a reason over 300 characters.
        def report
          review = Review.find_by(id: params[:id], coach_profile_id: coach_profile.id)
          return render_error(:not_found, "not_found", NOT_FOUND) unless review

          reported = ::Reviews::Report.call(review: review, coach: coach_profile, reason: params[:reason], now: Time.current)
          render json: { id: reported.report&.id, line: reported.line }
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
