module Api
  module V1
    module Coach
      class LessonsController < CoachController
        limit_sends only: :update
        limit_distances only: %i[create update place_charge]

        def index
          render json: ::Coach::LessonList.new(coach_profile, list: params.fetch(:list, "upcoming").to_s, page: params[:page]).call
        rescue ::Coach::LessonList::InvalidList
          render_error :unprocessable_entity, "invalid_list", "list must be upcoming, completed or cancelled."
        end

        # One of the coach's lessons, as the lesson details screen shows it. Another coach's lesson,
        # or an id that is no lesson, is not found.
        def show
          # A booking that became a group class has the class's screen, not a lesson's.
          lesson = Lesson.where.not(status: "class_made").find_by(id: params[:id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          # The coach opening a lesson the student cancelled is when they saw it (LessonEvent).
          LessonEvent.seen!(lesson, current_user)
          render json: ::Coach::LessonDetails.new(coach_profile, lesson).call
        end

        # POST /api/v1/coach/lessons, with what POST /api/v1/coach/lesson_links takes: the lesson is
        # booked as confirmed, paid with the student's credit (Lessons::BookConfirmed). The same
        # lesson sent again answers 200 with the lesson already booked.
        def create
          lesson = ::Lessons::BookConfirmed.new(coach_profile, params, now: Time.current).call
          render json: { lesson_id: lesson.id, notice: ::Lessons::BookConfirmed.booked_line(lesson) },
                 status: lesson.previously_new_record? ? :created : :ok
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # PATCH /api/v1/coach/lessons/:id {title, note_for_student, private_note, location_name, court_booker,
        # charge_distance, scope, shown}: the lesson details as they now stand. 409 note_changed with the notes as they read
        # now when a note was rewritten on another phone since the screen showed it (shown), and 409 place_charge_changed when
        # the place does something else to the price than it showed.
        def update
          lesson = Lesson.find_by(id: params[:id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          ::Lessons::EditDetails.new(coach_profile, lesson, params, now: Time.current).call
          render json: ::Coach::LessonDetails.new(coach_profile, lesson.reload).call
        rescue ::Lessons::EditDetails::NoteChanged => e
          render json: { error: { code: e.code, message: e.message, notes: e.notes } }, status: e.http_status
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/lessons/:id/place_charge {location_name, place_id, scope}: what changing to that place would
        # do to the distance charge, and what the coach can choose about it. It changes nothing (a POST: the place stays out
        # of the address).
        def place_charge
          lesson = Lesson.find_by(id: params[:id], coach_profile: coach_profile)
          return render_error(:not_found, "not_found", Copy.refusal("not_found")) unless lesson

          render json: ::Lessons::EditDetails.new(coach_profile, lesson, params, now: Time.current).place_charge
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
