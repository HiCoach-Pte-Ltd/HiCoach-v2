module Api
  module V1
    module Student
      # Another time for a skipped week in the app (piece A9, 4; spec, "Picking another time for a skipped
      # week"): the service and sentences of hicoach.app/home/weeks/<id> (Web::SkippedWeeksController). A week
      # of the login's family that can't have another time picked any more is refused (week_not_open); any
      # other id is "not found". The same request sent again (its answer was lost on the way) gets the answer of the
      # first (SkippedWeeks::Ask.made_before).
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
          note = text_param(:note)
          sent(::SkippedWeeks::Ask.new(current_user, @week, times: times, note: note, shown_cents: params[:shown_cents], now: Time.current).call)
        rescue ::Requests::Refused => e
          # The first was still being saved when this one looked for the week.
          raise unless e.code == "week_not_open" && sent_before
        end

        private

        def times = @times ||= ::Student::SkippedWeekPage.times_sent(params[:times])

        def sent_before
          result = ::SkippedWeeks::Ask.made_before(current_user, params[:id], times: times)
          sent(result) if result
        end

        def sent(result) = render(json: ::Student::App::SkippedWeekScreen.sent(result, current_user, now: Time.current))

        # A refusal for the card carries hicoach.app's card page, which comes back to this week, as booking's does.
        def refused(error)
          web_url = (card_url if %w[card_needed payment_owed].include?(error.code))
          render json: { error: { code: error.code, message: error.message, web_url: web_url }.compact }, status: error.http_status
        end

        def card_url = WebAddress.url("account/card?return_to=#{::Student::SkippedWeekPage.path(@week)}")

        def find_week
          @week = ::SkippedWeeks.find(current_user, params[:id], now: Time.current)
          return if @week || (request.post? && sent_before)
          return not_found unless ::SkippedWeeks.family_week?(current_user, params[:id])

          render_error(:conflict, "week_not_open", Copy.refusal("week_not_open"))
        end
      end
    end
  end
end
