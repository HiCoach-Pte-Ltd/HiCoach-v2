module Web
  # The student's home, hicoach.app/home, and a lesson's own page under it (spec, "Student side,
  # 8 Dec 2026"). Signed out, the home shows the sign-in buttons; a lesson someone else pays for is
  # "not found", the same as one that doesn't exist.
  class HomeController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(request.path) }

    # GET /home
    def show
      @home = ::Student::Home.new(current_user, now: Time.current) if current_user
    end

    # GET /home/lessons/:id
    def lesson
      return redirect_to("/home") unless current_user

      lesson = ::Student::LessonPage.find(current_user, params[:id])
      return not_found unless lesson

      @page = ::Student::LessonPage.new(lesson, current_user, now: Time.current)
      # A hold waiting for the student's bank: the page asks them to approve it (Payments::Approval).
      @approve_by = Payments::Approval.new(lesson, current_user, now: Time.current).approve_by
      @approve_path = payment_page_path(lesson.id, return_to: request.path)
      redirect_to @page.link_path if @page.link_path
    end
  end
end
