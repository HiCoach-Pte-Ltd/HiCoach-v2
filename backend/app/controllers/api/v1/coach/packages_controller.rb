module Api
  module V1
    module Coach
      # The packages the coach offers: hours of one sport for one price (Coach::Packages). An id that
      # isn't one of the coach's packages, or is one they deleted, is not found.
      class PackagesController < CoachController
        rescue_from ::Requests::Refused do |e|
          e.code == "not_found" ? render_error(:not_found, e.code, e.message) : render_error(e.http_status, e.code, e.message)
        end

        # GET /api/v1/coach/packages
        def index
          render json: packages.call
        end

        # GET /api/v1/coach/packages/preview?sport_id=...&hours=10&price_cents=90000[&expiry_weeks=52&payout=per_lesson]
        # or discount_percent=10 in place of price_cents; or ?id=...&price_cents=85000 for a change to one of the coach's packages.
        def preview
          render json: packages.preview(fields.merge(id: params[:id]))
        end

        # POST /api/v1/coach/packages {sport_id, hours, price_cents or discount_percent, expiry_weeks, payout}
        def create
          render json: packages.create!(fields), status: :created
        end

        # PATCH /api/v1/coach/packages/:id {price_cents or discount_percent, expiry_weeks, payout, status}
        def update
          render json: packages.update!(params[:id], fields)
        end

        # DELETE /api/v1/coach/packages/:id
        def destroy
          render json: packages.remove!(params[:id])
        end

        private

        def packages = ::Coach::Packages.new(coach_profile)

        def fields
          %i[sport_id hours price_cents discount_percent expiry_weeks payout status shown].index_with { params[_1] }
        end
      end
    end
  end
end
