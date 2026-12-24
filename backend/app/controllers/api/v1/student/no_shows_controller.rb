module Api
  module V1
    module Student
      # Reporting that the coach didn't show up, in the app (piece A10, 2; spec, "Weather reports, coach no-show
      # and contests"): the services and sentences of hicoach.app/home/lessons/<id>/no-show (Web::NoShowsController).
      # Whoever can change the lesson can (Family); any other lesson, and a booking that became a group class, is
      # "not found". A lesson of the family's that can't be reported now is refused (not_reportable); a report that
      # no longer waits can't be taken back (not_waiting).
      class NoShowsController < StudentController
        before_action :find_lesson
        rescue_from(::Requests::Refused) { |e| render_error(e.http_status, e.code, e.message) }

        # GET /api/v1/student/lessons/:id/no_show
        def show
          ::Student::NoShowPage.check_open!(@lesson, now: Time.current)
          render json: ::Student::App::NoShowScreen.new(@lesson, current_user, now: Time.current).call
        end

        # POST /api/v1/student/lessons/:id/no_show
        def create
          once(done: -> { sent_again.no_show?(@lesson) }) { ::NoShows::Report.new(current_user, @lesson, now: Time.current).call }
          done ::Student::NoShowPage.done_notice(@lesson)
        end

        # POST /api/v1/student/lessons/:id/no_show/take_back
        def take_back
          ::NoShows::TakeBack.new(@lesson, by: current_user, now: Time.current).call
          done ::Student::NoShowPage::TAKEN_BACK_NOTICE
        end

        private

        def done(notice)
          render json: ::Student::App::NoShowScreen.done(@lesson, current_user, notice: notice, now: Time.current)
        end

        def find_lesson
          @lesson = ::Student::LessonPage.find(current_user, params[:id])
          not_found if @lesson.nil? || @lesson.status == "class_made"
        end
      end
    end
  end
end
