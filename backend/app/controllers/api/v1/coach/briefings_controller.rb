module Api
  module V1
    module Coach
      # The coach's daily briefing (spec, "Notifications (Decided)"; slice 8, piece 7): tomorrow's
      # confirmed lessons and group classes, for the screen the 8 pm push opens (Reminders::Briefing).
      class BriefingsController < CoachController
        DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

        # GET /api/v1/coach/briefing?date=2026-12-14
        # date: the day to list, as the push's address carries it, so a briefing opened after midnight
        # still shows the day it was about. Tomorrow without it.
        def show
          now = Time.current
          date = params[:date].present? ? parse_date(params[:date]) : now.to_date + 1
          return render_error(:unprocessable_entity, "invalid_date", "Use a date like 2026-12-14.") unless date

          items = ::Reminders::Briefing.items(coach_profile, date)
          render json: { date: date.iso8601, line: ::Reminders::Briefing.line(items, date, now: now), items: items.map { item(_1) } }
        end

        private

        def parse_date(value)
          Date.iso8601(value) if value.is_a?(String) && value.match?(DATE_FORMAT)
        rescue Date::Error
          nil
        end

        # A lesson names its student; a group class its title.
        def item(item)
          record = item.record
          { kind: item.kind, id: record.id, starts_at: ::Coach::LessonCard.iso(record.starts_at), ends_at: ::Coach::LessonCard.iso(record.ends_at),
            time: Copy.times(record.starts_at, record.ends_at), name: item.kind == "lesson" ? record.learner.name : record.shown_title,
            place: Places.line(record) || (Places::NONE_YET if item.kind == "lesson") }
        end
      end
    end
  end
end
