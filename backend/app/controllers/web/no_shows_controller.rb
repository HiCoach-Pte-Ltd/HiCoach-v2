module Web
  # The student, or a parent, reports that the coach didn't show up, or takes the report back (spec,
  # "Weather reports, coach no-show and contests", Joshua, 10 Dec 2026). Whoever can change the lesson
  # can (Family); anyone else's lesson is "not found".
  class NoShowsController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number(lesson_path) }
    before_action :find_lesson

    # GET /home/lessons/:id/no-show
    def show
      return redirect_to(lesson_path) unless ::NoShows::Report.open?(@lesson, now: Time.current)

      @page = ::Student::NoShowPage.new(@lesson, current_user)
    end

    # POST /home/lessons/:id/no-show
    def create
      once(done: -> { sent_again.no_show?(@lesson) }) { ::NoShows::Report.new(current_user, @lesson, now: Time.current).call }
      back_to_lesson ::Student::NoShowPage.done_notice(@lesson, phone: told_on_phone?)
    rescue Requests::Refused => e
      back_to_lesson e.message, :error
    end

    # POST /home/lessons/:id/no-show/take_back
    def take_back
      ::NoShows::TakeBack.new(@lesson, by: current_user, now: Time.current).call
      back_to_lesson ::Student::NoShowPage::TAKEN_BACK_NOTICE
    rescue Requests::Refused => e
      back_to_lesson e.message, :error
    end

    private

    def back_to_lesson(message, kind = :notice)
      flash[kind] = message
      redirect_to lesson_path
    end

    def find_lesson
      return go_sign_in unless current_user

      @lesson = ::Student::LessonPage.find(current_user, params[:id])
      not_yours("lesson") unless @lesson
    end

    def lesson_path = "/home/lessons/#{params[:id]}"
  end
end
