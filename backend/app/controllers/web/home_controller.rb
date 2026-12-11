module Web
  # The student's home, hicoach.app/home, and a lesson's own page under it, with cancelling (spec,
  # "Student side, 8 Dec 2026"). Signed out, the home shows the sign-in buttons; a lesson that is
  # neither the login's nor their child's (Family) is "not found", the same as one that doesn't exist.
  class HomeController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action -> { ask_for_number(request.path) }

    # GET /home
    def show
      @home = ::Student::Home.new(current_user, now: Time.current) if current_user
    end

    # GET /home/history {page}: past lessons and classes.
    def history
      @history = ::Student::History.new(current_user, now: Time.current, page: params[:page]) if current_user
    end

    # GET /home/lessons/:id
    def lesson
      return redirect_to("/home") unless current_user

      lesson = ::Student::LessonPage.find(current_user, params[:id])
      return not_found unless lesson

      @page = ::Student::LessonPage.new(lesson, current_user, now: Time.current)
      # The student opening a lesson the coach cancelled is when they saw it (LessonEvent).
      LessonEvent.seen!(lesson, current_user)
      # A hold waiting for the student's bank: the page asks them to approve it (Payments::Approval).
      @approve_by = Payments::Approval.new(lesson, current_user, now: Time.current).approve_by
      @approve_path = payment_page_path(lesson.id, return_to: request.path)
      redirect_to @page.link_path if @page.link_path
    end

    # GET /home/lessons/:id/cancel {scope}: asks first, and says what cancelling costs.
    def cancel
      return unless (lesson = find_lesson)
      return redirect_to(lesson_path(lesson)) unless ::Lessons::CancelByStudent.cancellable?(lesson, now: Time.current)

      scope = params[:scope].presence_in(::Lessons::CancelByStudent::SCOPES)
      scope = nil if scope == "all_later" && !::Lessons::CancelByStudent.series?(lesson)
      @cancel = ::Student::CancelPage.new(lesson, scope: scope, now: Time.current, user: current_user)
    end

    # POST /home/lessons/:id/cancel {scope, note}
    def cancel_lesson
      return unless (lesson = find_lesson)

      lessons = ::Lessons::CancelByStudent.new(current_user, lesson, scope: params[:scope], note: params[:note], now: Time.current).call
      flash[:notice] = ::Student::CancelPage.done_notice(lessons, Copy.first_name(lesson.coach_profile.user.name))
      redirect_to lesson_path(lesson)
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to lesson_path(lesson)
    end

    # POST /home/lessons/:id/take_back: takes back a booking the coach hasn't answered (for the
    # first lesson of a weekly request, the whole request).
    def take_back
      return unless (lesson = find_lesson)

      series = lesson.recurring_series
      record = series&.status == "waiting_for_coach" ? series : lesson
      ::Requests::TakeBack.new(current_user, record, now: Time.current).call
      flash[:notice] = TAKEN_BACK
      redirect_to "/home"
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to lesson_path(lesson)
    end

    # GET /home/requests/:id: a weekly request, which has no lesson until the coach accepts.
    def weekly_request
      return redirect_to("/home") unless current_user

      series = ::Student::WeeklyRequestPage.find(current_user, params[:id])
      return not_found unless series

      @page = ::Student::WeeklyRequestPage.new(series, current_user)
      redirect_to @page.class_path if @page.class_path
    end

    # POST /home/requests/:id/take_back
    def take_back_weekly
      return redirect_to("/home") unless current_user

      series = ::Student::WeeklyRequestPage.find(current_user, params[:id])
      return not_found unless series

      ::Requests::TakeBack.new(current_user, series, now: Time.current).call
      flash[:notice] = TAKEN_BACK
      redirect_to "/home"
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to "/home/requests/#{series.id}"
    end

    TAKEN_BACK = "You took your request back. Nothing is charged.".freeze

    private

    # The lesson, if the signed-in login pays for it; else the home (signed out) or "not found".
    def find_lesson
      unless current_user
        redirect_to("/home")
        return
      end

      ::Student::LessonPage.find(current_user, params[:id]) || (not_found && nil)
    end

    def lesson_path(lesson) = "/home/lessons/#{lesson.id}"
  end
end
