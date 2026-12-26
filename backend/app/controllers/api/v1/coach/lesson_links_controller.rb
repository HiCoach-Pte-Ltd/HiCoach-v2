module Api
  module V1
    module Coach
      # The coach sends a lesson or a series as a link (spec, "Payment links").
      class LessonLinksController < CoachController
        limit_distances only: %i[check create]

        # GET /api/v1/coach/lesson_links/check?starts_at=...&duration_minutes=60&repeats=false&sport_id=...
        # The coach's Google Calendar is read again first (at most once a minute), so the clash
        # warning goes by the calendar as it is now (GoogleCalendar::BusyNow).
        # With student[learner_id] and student[payer_id], `confirm` says whether the lesson can be
        # booked as confirmed for that student (Lessons::BookConfirmed.offer).
        def check
          ::GoogleCalendar::BusyNow.read(current_user, now: Time.current)
          result = ::LessonLinks::Check.for_params(coach_profile, params, now: Time.current)
          offer = ::Lessons::BookConfirmed.offer(coach_profile, params, now: Time.current) unless result[:refusal]
          render json: result.merge(confirm: offer)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # GET /api/v1/coach/lesson_links/next_free?duration_minutes=60
        # Where New lesson's time starts: the coach's next free time inside their weekly hours (issue #261).
        def next_free
          ::GoogleCalendar::BusyNow.read(current_user, now: Time.current)
          length = params[:duration_minutes].to_i
          length = 60 unless ::LessonLinks::Form::LENGTHS.include?(length)
          starts_at = ::Coach::NextFreeTime.call(coach_profile, length_minutes: length, now: Time.current)
          render json: { starts_at: starts_at && ::Coach::LessonCard.iso(starts_at) }
        end

        # POST /api/v1/coach/lesson_links {student, starts_at, duration_minutes, repeats, place_chosen_by,
        # location_name, court_booker, title, note_for_student, private_note, sport_id, shown}
        def create
          link = ::LessonLinks::Create.new(coach_profile, params, now: Time.current).call
          render json: { lesson_id: link.first_lesson.id, link: ::LessonLinks::Share.call(link) }, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
