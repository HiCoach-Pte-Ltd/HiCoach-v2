module Web
  # The student, or a parent, disagrees about a lesson, or answers the coach who does (spec, "Weather
  # reports, coach no-show and contests", Joshua, 11 Dec 2026). Whoever can change the lesson can
  # (Family); anyone else's lesson is "not found". Photos and PDFs go with the words, or are added to
  # them later (Disagreements::Files): the page's script asks for a link and sends each straight to the
  # bucket.
  class DisagreementsController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number(return_path) }
    before_action :find_lesson

    # GET /home/lessons/:id/disagree
    def show
      @page = page
      redirect_to return_path unless @page.writable?
    end

    # POST /home/lessons/:id/disagree {text, file_ids}. Words that can't be sent as typed stay in the
    # form, with the files that arrived.
    def create
      text = ::Disagreements::Page.text_sent(text_param(:text))
      once(done: -> { sent_again.disagreement?(@lesson, text: text, file_ids: params[:file_ids]) }) do
        ::Disagreements::Write.new(@lesson, user: current_user, side: "student", text: text, file_ids: params[:file_ids], now: Time.current).call
      end
      flash[:notice] = page.sent_line
      redirect_to return_path
    rescue Requests::Refused => e
      return back_with(e.message) if e.code == "cant_disagree"

      keep_form(e.message)
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      keep_form(Copy.refusal("media_unavailable"))
    end

    # GET /home/lessons/:id/disagree/files: adding files to words already sent.
    def files
      @page = page
      redirect_to return_path if @page.writable? || @page.files_form.nil?
    end

    # PUT /home/lessons/:id/disagree/files {file_ids}. Refused, the files that arrived stay in the form.
    def add_files
      once(done: -> { sent_again.files_added?(@lesson, params[:file_ids]) }) { uploads.add!(params[:file_ids]) }
      flash[:notice] = page.files_added_line
      redirect_to return_path
    rescue Requests::Refused => e
      keep_files(e.message)
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      keep_files(Copy.refusal("media_unavailable"))
    end

    # POST /home/lessons/:id/disagree/files {name, content_type, byte_size}, from the page's script:
    # where to send the file.
    def start_file
      render json: uploads.start!(name: params[:name], content_type: params[:content_type], byte_size: params[:byte_size]), status: :created
    rescue Requests::Refused => e
      render json: { error: e.message }, status: e.http_status
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      render json: { error: Copy.refusal("media_unavailable") }, status: :service_unavailable
    end

    # GET /home/lessons/:id/disagree/files/:file_id: opens a file either side sent.
    def file
      file = @lesson.disagreement&.files&.find_by(id: params[:file_id])
      return not_found unless file

      redirect_to ::Disagreements::Files.link!(file), allow_other_host: true
    rescue Requests::Refused => e
      back_with(e.message)
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      back_with(Copy.refusal("media_unavailable"))
    end

    private

    def page = ::Disagreements::Page.for(@lesson, side: "student", viewer: current_user, now: Time.current)

    def uploads = ::Disagreements::Files.new(@lesson, user: current_user, side: "student", now: Time.current)

    def keep_form(message)
      @page = page
      return back_with(message) unless @page.writable?

      @text = text_param(:text).to_s
      @kept = arrived
      @error = message
      render :show, status: :unprocessable_entity
    end

    def keep_files(message)
      @page = page
      return back_with(message) if @page.writable? || @page.files_form.nil?

      @kept = arrived
      @error = message
      render :files, status: :unprocessable_entity
    end

    def arrived = uploads.uploads.where(id: Array(params[:file_ids]).map(&:to_s)).order(:created_at)

    def back_with(message)
      flash[:error] = message
      redirect_to return_path
    end

    def find_lesson
      return go_sign_in unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      not_yours("lesson") unless @lesson
    end

    # The page of what it is about, and this one's own address.
    def return_path = "/home/lessons/#{params[:id]}"
    def disagree_path = "/home/lessons/#{params[:id]}/disagree"
    helper_method :return_path, :disagree_path
  end
end
