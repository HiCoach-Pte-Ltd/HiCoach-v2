module Api
  module V1
    module Coach
      # Everything waiting for the coach's answer, and the snooze of the alarm-style pop-up that shows
      # it (spec, "Notifications"). The app asks for this every minute, so the rain notices come along, the
      # mark that tells it to read its open screens again, and the Messages number.
      class RequestsController < CoachController
        # GET /api/v1/coach/requests
        def index
          now = Time.current
          # First: a notice that comes while the rest is read then changes the next answer's mark.
          news_mark = NoticeList.mark(current_user)
          render json: ::Coach::Requests.new(coach_profile).call(now: now)
            .merge(rain_notices: ::Rain::Notices.open_for(coach_profile, now: now), snoozed_until: snoozed_until(now),
                   news_mark: news_mark, unread_messages: ::Chat::Unread.total_for_coach(coach_profile))
        end

        # POST /api/v1/coach/requests/snooze
        # Hides the pop-up for 30 minutes from now, on every device. Snoozing again starts the 30
        # minutes afresh.
        def snooze
          now = Time.current
          coach_profile.update!(requests_snoozed_until: now + ::Coach::Requests::SNOOZE)
          render json: { snoozed_until: snoozed_until(now) }
        end

        private

        # nil once it has passed.
        def snoozed_until(now)
          till = coach_profile.requests_snoozed_until
          ::Coach::LessonCard.iso(till) if till && till > now
        end
      end
    end
  end
end
