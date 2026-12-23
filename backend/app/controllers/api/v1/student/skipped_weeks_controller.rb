module Api
  module V1
    module Student
      # Another time for a skipped week in the app (piece A9, 4; spec, "Picking another time for a skipped
      # week"): the service and sentences of hicoach.app/home/weeks/<id> (Web::SkippedWeeksController). A week
      # of the login's family that can't have another time picked any more is refused (week_not_open); any
      # other id is "not found".
      class SkippedWeeksController < StudentController
        before_action :find_week
        rescue_from(::Requests::Refused) { |e| refused(e) }

        # GET /api/v1/student/skipped_weeks/:id
        def show
          page = ::Student::SkippedWeekPage.new(@week, current_user, now: Time.current)
          render json: ::Student::App::SkippedWeekScreen.new(page, current_user).call
        end

        # POST /api/v1/student/skipped_weeks/:id {times: [ISO 8601], note, shown_cents}
        def create
          times = ::Student::SkippedWeekPage.times_sent(params[:times])
          note = text_param(:note)
          result = ::SkippedWeeks::Ask.new(current_user, @week, times: times, note: note, shown_cents: params[:shown_cents], now: Time.current).call
          render json: ::Student::App::SkippedWeekScreen.sent(result, current_user, now: Time.current)
        end

        private

        # A refusal for the card carries hicoach.app's card page, which comes back to this week, as booking's does.
        def refused(error)
          web_url = (card_url if %w[card_needed payment_owed].include?(error.code))
          render json: { error: { code: error.code, message: error.message, web_url: web_url }.compact }, status: error.http_status
        end

        def card_url = WebAddress.url("account/card?return_to=#{::Student::SkippedWeekPage.path(@week)}")

        def find_week
          @week = ::SkippedWeeks.find(current_user, params[:id], now: Time.current)
          return if @week
          return not_found unless ::SkippedWeeks.family_week?(current_user, params[:id])

          render_error(:conflict, "week_not_open", Copy.refusal("week_not_open"))
        end
      end
    end
  end
end
