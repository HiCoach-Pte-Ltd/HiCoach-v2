module Api
  module V1
    module Coach
      # What a coach receives from an hourly rate after HiCoach's fee, and the rate to charge to
      # receive the amount typed (Coach::PriceAdvice). A package's advice comes with its preview.
      class PriceAdviceController < CoachController
        rescue_from(::Requests::Refused) { |e| render_error(e.http_status, e.code, e.message) }

        # GET /api/v1/coach/price_advice?rate_cents=8000[&per=student | &lesson=<id>, one of the coach's own booked lessons]
        def show
          rate = Integer(params[:rate_cents].to_s, 10, exception: false)
          lesson = Lesson.find_by(id: params[:lesson], coach_profile: coach_profile) if params[:lesson]
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) if params[:lesson] && !lesson

          render json: ::Coach::PriceAdvice.rate(rate, per_student: params[:per] == "student", lesson: lesson)
        end
      end
    end
  end
end
