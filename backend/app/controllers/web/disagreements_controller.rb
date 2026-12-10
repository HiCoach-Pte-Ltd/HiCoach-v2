module Web
  # The student, or a parent, disagrees about a lesson, or answers the coach who does (spec, "Weather
  # reports, coach no-show and contests", Joshua, 11 Dec 2026). Whoever can change the lesson can
  # (Family); anyone else's lesson is "not found".
  class DisagreementsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(lesson_path) }
    before_action :find_lesson

    # GET /home/lessons/:id/disagree
    def show
      @page = page
      redirect_to lesson_path unless @page.writable?
    end

    # POST /home/lessons/:id/disagree {text}. Words that can't be sent as typed stay in the form.
    def create
      ::Disagreements::Write.new(@lesson, user: current_user, side: "student", text: params[:text], now: Time.current).call
      flash[:notice] = page.sent_line
      redirect_to lesson_path
    rescue Requests::Refused => e
      return back_with(e.message) unless e.code == "disagree_text"

      @page = page
      @text = params[:text].to_s
      @error = e.message
      render :show, status: :unprocessable_entity
    end

    private

    def page = ::Disagreements::Page.new(@lesson, side: "student", viewer: current_user, now: Time.current)

    def back_with(message)
      flash[:error] = message
      redirect_to lesson_path
    end

    def find_lesson
      return redirect_to("/home") unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      not_found unless @lesson
    end

    def lesson_path = "/home/lessons/#{params[:id]}"
    helper_method :lesson_path
  end
end
