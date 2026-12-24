module Web
  # The student, or a parent, reports that the coach didn't show up for one place in a group class, or takes the
  # report back: a lesson's page and rules (NoShowsController). Whoever can change the place can (Family); anyone
  # else's place, and one given up, is "not found".
  class ClassNoShowsController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number("/home/classes/#{params[:id]}/no-show") }
    before_action :find_place

    # GET /home/classes/:id/no-show
    def show
      return redirect_to(class_path) unless ::NoShows::Report.open?(@place, now: Time.current)

      @page = ::Student::ClassNoShowPage.new(@place, current_user)
      render "web/no_shows/show"
    end

    # POST /home/classes/:id/no-show
    def create
      once(done: -> { sent_again.no_show?(@place) }) { ::NoShows::Report.new(current_user, @place, now: Time.current).call }
      back_to_class ::Student::ClassNoShowPage.done_notice(@place, phone: told_on_phone?)
    rescue Requests::Refused => e
      back_to_class e.message, :error
    end

    # POST /home/classes/:id/no-show/take_back
    def take_back
      ::NoShows::TakeBack.new(@place, by: current_user, now: Time.current).call
      back_to_class ::Student::ClassNoShowPage::TAKEN_BACK_NOTICE
    rescue Requests::Refused => e
      back_to_class e.message, :error
    end

    private

    def back_to_class(message, kind = :notice)
      flash[kind] = message
      redirect_to class_path
    end

    def find_place
      return go_sign_in unless current_user

      @place = Family.places(current_user).confirmed.includes(:learner, group_class: { coach_profile: :user }).find_by(id: params[:id])
      not_yours("class") unless @place
    end

    def class_path = ::Student::ClassNoShowPage.class_path(@place)
  end
end
