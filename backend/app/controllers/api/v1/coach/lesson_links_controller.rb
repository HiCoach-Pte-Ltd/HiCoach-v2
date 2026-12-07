module Api
  module V1
    module Coach
      # The coach sends a lesson or a series as a link (spec, "Payment links").
      class LessonLinksController < CoachController
        # GET /api/v1/coach/lesson_links/check?starts_at=...&duration_minutes=60&repeats=false&sport_id=...
        def check
          render json: ::LessonLinks::Check.for_params(coach_profile, params, now: Time.current)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/lesson_links {student, starts_at, duration_minutes, repeats, place_chosen_by,
        # location_name, court_booker, title, note_for_student, private_note, sport_id}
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
