module Web
  # The student's lesson link page, hicoach.app/l/CODE (spec, "Payment links"): the lesson and its
  # price, signing in, and confirming; once answered, the booking details or why it closed.
  class LessonLinksController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_link
    before_action -> { ask_for_number(page_path) }

    # GET /l/:code
    def show
      @page = LessonLinks::Page.new(@link, current_user, now: Time.current)
    end

    # POST /l/:code/confirm {learner_name, birth_year, location_name}
    def confirm
      return redirect_to(page_path) unless current_user

      result = LessonLinks::Confirm.new(@link, current_user, now: Time.current,
                                        learner_name: params[:learner_name], birth_year: params[:birth_year],
                                        location_name: params[:location_name]).call
      if result.status == :confirmed
        current_user.update!(roles: current_user.roles | [ @link.for_child ? "parent" : "student" ])
      end
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:confirm_error] = e.message
      flash[:learner_name] = params[:learner_name]
      flash[:birth_year] = params[:birth_year].to_s.first(4)
      flash[:location_name] = params[:location_name]
      # The bank wants to approve the hold with the student: that page, then back here to confirm.
      return redirect_to(payment_page_path(@link.first_lesson.id, return_to: page_path)) if e.code == "card_needs_approval"

      redirect_to page_path
    end

    private

    def find_link
      @link = LessonLink.find_by_code(params[:code])
      not_found unless @link
    end

    def page_path = "/l/#{@link.display_code}"
  end
end
