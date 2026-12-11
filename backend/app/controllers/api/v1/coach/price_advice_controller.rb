module Api
  module V1
    module Coach
      # What a coach receives from an hourly rate after HiCoach's fee, and the rate to charge to
      # receive the amount typed (Coach::PriceAdvice). A package's advice comes with its preview.
      class PriceAdviceController < CoachController
        rescue_from(::Requests::Refused) { |e| render_error(e.http_status, e.code, e.message) }

        # GET /api/v1/coach/price_advice?rate_cents=8000[&per=student]
        # GET /api/v1/coach/price_advice?rate_cents=18000&per=month&duration_minutes=60: a month of a weekly class
        def show
          rate = Integer(params[:rate_cents].to_s, 10, exception: false)
          if params[:per] == "month"
            minutes = Integer(params[:duration_minutes].to_s, 10, exception: false)
            return render json: ::Coach::PriceAdvice.month(rate, minutes)
          end

          render json: ::Coach::PriceAdvice.rate(rate, per_student: params[:per] == "student")
        end
      end
    end
  end
end
