module Api
  module V1
    module Student
      class LessonsController < StudentController
        # GET /api/v1/student/lessons: everything still to come.
        def index
          render json: ::Student::App::ComingUp.new(current_user, now: Time.current).call
        end

        # GET /api/v1/student/lessons/history {page}
        def history
          render json: ::Student::App::PastLessons.new(current_user, now: Time.current, page: params[:page].to_s).call
        end

        # GET /api/v1/student/lessons/:id. A lesson that is neither the login's nor their child's is "not
        # found", the same as one that doesn't exist, and so is a booking that became a group class.
        def show
          lesson = ::Student::LessonPage.find(current_user, params[:id])
          return not_found if lesson.nil? || lesson.status == "class_made"

          # The student opening a lesson the coach cancelled is when they saw it (LessonEvent).
          LessonEvent.seen!(lesson, current_user)
          page = ::Student::LessonPage.new(lesson, current_user, now: Time.current)
          render json: ::Student::App::LessonScreen.new(page, current_user, now: Time.current).call
        end
      end
    end
  end
end
