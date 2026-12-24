module Api
  module V1
    module Student
      # Reporting a problem with a lesson (a disagreement), with photos and PDFs, in the app (piece A10, 3; spec, "Weather
      # reports, coach no-show and contests"): the services and sentences of hicoach.app/home/lessons/<id>/disagree
      # (Web::DisagreementsController), with the coach API's upload flow (Api::V1::Coach::DisagreementsController).
      # Whoever can change the lesson can (Family); any other lesson, and a booking that became a group class, is "not
      # found", and so is a file that wasn't sent on this lesson. Writing moves no money: staff decide in the admin panel.
      class DisagreementsController < StudentController
        before_action :find_lesson
        rescue_from ::Requests::Refused do |e|
          render_error(e.code == "media_unavailable" ? :service_unavailable : e.http_status, e.code, e.message)
        end
        rescue_from MediaStore::Unavailable do |e|
          Rails.error.report(e, handled: true)
          render_error(:service_unavailable, "media_unavailable", Copy.refusal("media_unavailable"))
        end

        # GET /api/v1/student/lessons/:id/disagreement
        def show
          ::Student::App::DisagreementScreen.check_open!(@lesson, now: @now)
          render json: ::Student::App::DisagreementScreen.for(@lesson, current_user, now: @now).call
        end

        # POST /api/v1/student/lessons/:id/disagreement {text, file_ids}
        def create
          text = ::Disagreements::Page.text_sent(text_param(:text))
          once(done: -> { sent_again.disagreement?(@lesson, text: text, file_ids: params[:file_ids]) }) do
            ::Disagreements::Page.check_writable!(@lesson, side: "student", now: @now)
            ::Disagreements::Write.new(@lesson, user: current_user, side: "student", text: text, file_ids: params[:file_ids], now: @now).call
          end
          done page.sent_line
        end

        # POST /api/v1/student/lessons/:id/disagreement/files {name, content_type, byte_size}: where to send one file.
        def start_file
          render json: files.start!(name: params[:name], content_type: params[:content_type], byte_size: params[:byte_size]), status: :created
        end

        # PUT /api/v1/student/lessons/:id/disagreement/files {file_ids}: adds files to the words already sent.
        def add_files
          once(done: -> { sent_again.files_added?(@lesson, params[:file_ids]) }) { files.add!(params[:file_ids]) }
          done page.files_added_line
        end

        # GET /api/v1/student/lessons/:id/disagreement/files/:file_id: a link that shows a file either side sent.
        def file
          file = @lesson.disagreement&.files&.find_by(id: params[:file_id])
          return render_error(:not_found, "not_found", "That file isn't there any more.") unless file

          render json: { url: ::Disagreements::Files.link!(file) }
        end

        private

        def page = ::Disagreements::Page.for(@lesson.reload, side: "student", viewer: current_user, now: @now)

        def files = ::Disagreements::Files.new(@lesson, user: current_user, side: "student", now: @now)

        def done(notice)
          render json: ::Student::App::DisagreementScreen.done(@lesson, current_user, notice: notice, now: @now)
        end

        def find_lesson
          @now = Time.current
          @lesson = ::Student::LessonPage.find(current_user, params[:id])
          not_found if @lesson.nil? || @lesson.status == "class_made"
        end
      end
    end
  end
end
