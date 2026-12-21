module Api
  module V1
    module Coach
      # The coach's own promo codes (Coach::PromoCodes). An id that isn't one of the coach's codes is not
      # found. Stopping twice is fine: the answer is the screen as it stands.
      class PromoCodesController < CoachController
        rescue_from ::Requests::Refused do |e|
          e.code == "not_found" ? render_error(:not_found, e.code, e.message) : render_error(e.http_status, e.code, e.message)
        end

        # GET /api/v1/coach/promo_codes
        def index
          render json: codes.call
        end

        # GET /api/v1/coach/promo_codes/preview?percent_off=50, or ?amount_off_cents=1000
        def preview
          render json: codes.preview(%i[percent_off amount_off_cents].index_with { whole(params[_1]) })
        end

        # POST /api/v1/coach/promo_codes {code, percent_off or amount_off_cents, packages, weekly, weeks,
        # new_students_only, max_uses, ends_on}
        def create
          render json: codes.create!(fields), status: :created
        end

        # DELETE /api/v1/coach/promo_codes/:id
        def destroy
          render json: codes.stop!(params[:id])
        end

        private

        def codes = ::Coach::PromoCodes.new(coach_profile)

        def fields
          %i[code percent_off amount_off_cents packages weekly weeks new_students_only max_uses ends_on].index_with { params[_1] }
        end

        # A query string's number: "50" is 50; anything else stays as sent, to be refused.
        def whole(value) = value.is_a?(String) ? Integer(value, 10, exception: false) || value : value
      end
    end
  end
end
