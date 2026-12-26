module Api
  module V1
    module Coach
      # The coach sets a holiday for whole Singapore days, after reviewing it. Dates are "YYYY-MM-DD".
      class HolidaysController < CoachController
        include HolidayDates

        # Removed by another request after find_holiday: the same holiday open on two devices.
        rescue_from(ActiveRecord::RecordNotFound) { holiday_not_found }

        # GET /api/v1/coach/holidays: the coach's holidays that haven't ended, soonest first.
        def index
          render json: { holidays: ::Coach::HolidayList.new(coach_profile, now: Time.current).call }
        end

        # GET /api/v1/coach/holidays/preview?starts_on=2026-12-24&ends_on=2026-12-27
        def preview
          render json: ::Coach::HolidayPreview.new(coach_profile, **dates, now: Time.current).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/holidays {starts_on, ends_on, shown}: shown is the preview's
        def create
          asked = dates.merge(now: Time.current)
          set = nil
          answer = once(done: -> { set = sent_again.holiday(**asked) }) { ::Holidays::Set.new(coach_profile, **asked, shown: text_param(:shown)).call }
          render json: answer || set, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # GET /api/v1/coach/holidays/:id/change_preview: removing the holiday, or, with starts_on and
        # ends_on, changing its dates. Changes nothing.
        def change_preview
          return unless (holiday = find_holiday)

          render json: ::Holidays::Change.new(holiday, **dates_if_sent, now: Time.current).preview
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # PATCH /api/v1/coach/holidays/:id {starts_on, ends_on}
        def update
          return unless (holiday = find_holiday)

          render json: ::Holidays::Change.new(holiday, **dates, now: Time.current, seen: seen_dates, shown: text_param(:shown)).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # DELETE /api/v1/coach/holidays/:id
        def destroy
          return unless (holiday = find_holiday)

          render json: ::Holidays::Change.new(holiday, now: Time.current, seen: seen_dates, shown: text_param(:shown)).call
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        # The signed-in coach's holiday, or a 404 (another coach's, or no holiday).
        def find_holiday
          holiday = CoachHoliday.find_by(id: params[:id], coach_profile: coach_profile)
          holiday_not_found unless holiday
          holiday
        end

        def holiday_not_found = render_error(:not_found, "not_found", Copy.refusal("holiday_not_found"))
      end
    end
  end
end
