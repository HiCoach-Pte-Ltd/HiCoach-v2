module Api
  module V1
    module Coach
      # The coach disagrees about a lesson, or answers the student who does, with photos and PDFs to show
      # what happened (Disagreements::Files). Another coach's lesson, or an id that is no lesson, is not
      # found.
      class DisagreementsController < CoachController
        rescue_from ::Requests::Refused do |e|
          render_error(e.code == "media_unavailable" ? :service_unavailable : e.http_status, e.code, e.message)
        end
        rescue_from MediaStore::Unavailable do |e|
          Rails.error.report(e, handled: true)
          render_error(:service_unavailable, "media_unavailable", Copy.refusal("media_unavailable"))
        end

        before_action :find_lesson

        # POST /api/v1/coach/lessons/:lesson_id/disagreement {text, file_ids}
        def create
          text = ::Disagreements::Page.text_sent(text_param(:text))
          once(done: -> { sent_again.disagreement?(@lesson, text: text, file_ids: params[:file_ids]) }) do
            ::Disagreements::Write.new(@lesson, user: coach_profile.user, side: "coach", text: text, file_ids: params[:file_ids], now: @now).call
          end
          render_lesson
        end

        # POST /api/v1/coach/lessons/:lesson_id/disagreement/files {name, content_type, byte_size}
        def start_file
          render json: files.start!(name: params[:name], content_type: params[:content_type], byte_size: params[:byte_size]), status: :created
        end

        # PUT /api/v1/coach/lessons/:lesson_id/disagreement/files {file_ids}
        def add_files
          once(done: -> { sent_again.files_added?(@lesson, params[:file_ids]) }) { files.add!(params[:file_ids]) }
          render_lesson
        end

        # GET /api/v1/coach/lessons/:lesson_id/disagreement/files/:file_id
        def file
          file = @lesson.disagreement&.files&.find_by(id: params[:file_id])
          return render_error(:not_found, "not_found", "That file isn't there any more.") unless file

          render json: { url: ::Disagreements::Files.link!(file) }
        end

        private

        def find_lesson
          @now = Time.current
          @lesson = Lesson.find_by(id: params[:lesson_id], coach_profile: coach_profile)
          render_error(:not_found, "not_found", Copy.refusal("not_found")) unless @lesson
        end

        def files = ::Disagreements::Files.new(@lesson, user: coach_profile.user, side: "coach", now: @now)

        def render_lesson = render(json: ::Coach::LessonDetails.new(coach_profile, @lesson.reload, now: @now).call)
      end
    end
  end
end
