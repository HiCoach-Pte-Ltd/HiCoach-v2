module Web
  # The student's home, hicoach.app/home, and a lesson's own page under it, with cancelling (spec,
  # "Student side, 8 Dec 2026"), and the pages of the other three tabs the app has: Lessons, Messages
  # and Account (Joshua, 12 Dec 2026). Signed out, each tab shows the sign-in buttons; a lesson that is
  # neither the login's nor their child's (Family) is "not found", the same as one that doesn't exist.
  class HomeController < BaseController
    limit_open_pages

    before_action -> { ask_for_number(request.path) }
    # A coach's page opened from here goes back to Home, not to Find a coach (BookingPagesController).
    before_action -> { [ :find_from, :packages_of ].each { session.delete(_1) } }

    # GET /home
    def show
      @home = ::Student::Home.new(current_user, now: Time.current) if current_user
    end

    # GET /lessons: everything still to come, as the app's Lessons tab lists it.
    def lessons
      @lessons = ::Student::App::ComingUp.new(current_user, now: Time.current, web: true).call[:lessons] if current_user
    end

    # GET /messages: the person's chats, as the app's Messages tab lists them.
    def messages
      @chats = ::Student::App::ChatList.new(current_user, now: Time.current).call[:chats] if current_user
    end

    # GET /account: their name, the rows the app's Account tab has, and signing out.
    def account
      @account = ::Student::App::AccountScreen.new(current_user, now: Time.current).call if current_user
    end

    # GET /home/history {page}: past lessons and classes.
    def history
      @history = ::Student::History.new(current_user, now: Time.current, page: params[:page]) if current_user
    end

    # GET /account/payments {year}: what they paid and what came back.
    def payments
      @payments = ::Student::PaymentHistory.new(current_user, year: params[:year]) if current_user
    end

    # GET /home/lessons/:id
    def lesson
      return go_sign_in unless current_user

      lesson = ::Student::LessonPage.find(current_user, params[:id])
      return not_yours("lesson") unless lesson

      @page = ::Student::LessonPage.new(lesson, current_user, now: Time.current)
      # The student opening a lesson the coach cancelled is when they saw it (LessonEvent).
      LessonEvent.seen!(lesson, current_user)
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

    # POST /home/lessons/:id/cancel {scope, note, shown_cost}
    def cancel_lesson
      return unless (lesson = find_lesson)

      lessons = ::Lessons::CancelByStudent.new(current_user, lesson, scope: params[:scope], note: text_param(:note),
                                                                     shown_cost: text_param(:shown_cost), now: Time.current).call
      flash[:notice] = ::Student::CancelPage.done_notice(lessons, Copy.first_name(lesson.coach_profile.user.name), scope: params[:scope],
                                                     user: current_user, now: Time.current)
      redirect_to lesson_path(lesson)
    rescue Requests::Refused => e
      flash[:error] = e.message
      return redirect_to(lesson_path(lesson)) unless %w[cancel_cost_changed reason_needed].include?(e.code)

      # The same page again, with what it costs now and the note they typed.
      flash[:note] = text_param(:note).to_s.first(::Lessons::CancelByStudent::NOTE_MAX_LENGTH).presence
      redirect_to "#{lesson_path(lesson)}/cancel?#{{ scope: params[:scope] }.to_query}"
    end

    # POST /home/lessons/:id/take_back: takes back a booking the coach hasn't answered (for the
    # first lesson of a weekly request, the whole request).
    def take_back
      return unless (lesson = find_lesson)

      series = lesson.recurring_series
      record = series&.status == "waiting_for_coach" ? series : lesson
      ::Requests::TakeBack.new(current_user, record, now: Time.current, shown: text_param(:shown)).call
      flash[:notice] = ::Payments::TakenEarly.said(::Student::LessonPage::TAKEN_BACK_NOTICE, lesson.reload)
      redirect_to "/home"
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to lesson_path(lesson)
    end

    # GET /home/requests/:id: a weekly request, which has no lesson until the coach accepts.
    def weekly_request
      return go_sign_in unless current_user

      series = ::Student::WeeklyRequestPage.find(current_user, params[:id])
      return not_yours("request") unless series

      @page = ::Student::WeeklyRequestPage.new(series, current_user)
      redirect_to @page.class_path if @page.class_path
    end

    # POST /home/requests/:id/take_back
    def take_back_weekly
      return go_sign_in unless current_user

      series = ::Student::WeeklyRequestPage.find(current_user, params[:id])
      return not_yours("request") unless series

      ::Requests::TakeBack.new(current_user, series, now: Time.current).call
      flash[:notice] = ::Student::LessonPage::TAKEN_BACK_NOTICE
      redirect_to "/home"
    rescue Requests::Refused => e
      flash[:error] = e.message
      redirect_to "/home/requests/#{series.id}"
    end

    private

    TABS = { "show" => :home, "messages" => :messages, "account" => :account, "payments" => :account }.freeze
    private_constant :TABS

    # Home and the three tabs are their own; a lesson, the history and cancelling are under Lessons.
    def current_tab = TABS.fetch(action_name, :lessons)

    # The lesson, if the signed-in login pays for it; else the home (signed out) or "not found".
    def find_lesson
      unless current_user
        go_sign_in
        return
      end

      ::Student::LessonPage.find(current_user, params[:id]) || (not_yours("lesson") && nil)
    end

    def lesson_path(lesson) = "/home/lessons/#{lesson.id}"
  end
end
