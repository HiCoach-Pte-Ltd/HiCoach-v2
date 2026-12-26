module Api
  module V1
    module Coach
      # The sports the coach teaches and their rates, and adding a sport (Coach::Sports); a new rate,
      # previewed first, and the recurring classes it reaches (Prices::Preview, Prices::Change); and the
      # usual rates by group class size (GroupClasses::UsualRates). An id that isn't one of the coach's
      # sports is not found.
      class SportsController < CoachController
        rescue_from ::Requests::Refused do |e|
          e.code == "not_found" ? render_error(:not_found, e.code, e.message) : render_error(e.http_status, e.code, e.message)
        end

        # GET /api/v1/coach/sports
        def index
          render json: sports.call
        end

        # POST /api/v1/coach/sports {sport_id} or {name}
        def create
          render json: sports.add!(sport_id: params[:sport_id], name: text_param(:name)), status: :created
        end

        # GET /api/v1/coach/sports/:id/price_change?hourly_rate_cents=9000[&starts_on=2026-12-30]
        def price_change
          coach_sport = coach_profile.coach_sports.includes(:sport).find_by(id: params[:id].to_s)
          return render_error(:not_found, "not_found", "That isn't one of your sports.") unless coach_sport

          render json: ::Prices::Preview.new(coach_profile, coach_sport, params, now: Time.current).call
        end

        # PATCH /api/v1/coach/sports/:id {hourly_rate_cents, applies_to, series_ids, starts_on, shown}
        def update
          lines = ::Prices::Change.new(coach_profile, params[:id], params, now: Time.current).call
          render json: sports.call.merge(lines: lines)
        end

        # PUT /api/v1/coach/sports/:id/class_rates {rates: [{students: 2, hourly_rate_cents: 6000}, ...], changed: [2]}
        def class_rates
          ::GroupClasses::UsualRates.set!(coach_profile, params[:id], params[:rates], changed: params[:changed])
          render json: sports.call
        end

        # DELETE /api/v1/coach/sports/:id
        def destroy
          render json: sports.remove!(params[:id])
        end

        private

        def sports = ::Coach::Sports.new(coach_profile)
      end
    end
  end
end
