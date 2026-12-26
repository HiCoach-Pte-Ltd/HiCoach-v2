module Web
  # The student's lesson link page, hicoach.app/l/CODE (spec, "Payment links"): the lesson and its
  # price, signing in, and accepting or declining; once answered, the booking details or why it closed.
  class LessonLinksController < BaseController
    self.tab = :lessons
    self.form_comes_back = %w[confirm]
    limit_open_pages

    before_action :find_link
    before_action -> { ask_for_number(page_path) }

    # GET /l/:code
    def show
      @page = LessonLinks::Page.new(@link, current_user, now: Time.current)
    end

    # POST /l/:code/place {ticket, session, learner_name, birth_year}: the place the student picked
    # from the suggestions, saved with its distance charge before they confirm (the page then shows
    # the price with it). What they had typed in the confirm form comes along and is shown again.
    def place
      return redirect_to(page_path) unless current_user

      keep_typed
      LessonLinks::ChoosePlace.new(@link, current_user, now: Time.current, ticket: params[:ticket],
                                   session: params[:session]).call
      flash[:place_picked] = true
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:place_error] = e.message
      redirect_to page_path
    end

    # POST /l/:code/confirm {learner_name, birth_year, location_name, location_detail, shown_cents}
    def confirm
      return redirect_to(page_path) unless current_user

      refuse_closed!
      result = LessonLinks::Confirm.new(@link, current_user, now: Time.current,
                                        learner_name: text_param(:learner_name), birth_year: params[:birth_year],
                                        location_name: text_param(:location_name),
                                        location_detail: text_param(:location_detail),
                                        shown_cents: params[:shown_cents], shown_place: params[:shown_place],
                                        shown: params[:shown]&.to_s, shown_card: text_param(:shown_card)).call
      if result.status == :confirmed
        current_user.update!(roles: current_user.roles | [ @link.for_child ? "parent" : "student" ])
      end
      redirect_to page_path
    rescue Requests::Refused => e
      # Sent again (a double tap): the page says it is booked, or that the time was taken, as the first time.
      return redirect_to(page_path) if [ "link_closed", Paused::CODE ].include?(e.code) && %i[confirmed taken].include?(page_now.state)

      flash[:confirm_error] = e.message
      keep_typed
      # The bank wants to approve the hold with the student: that page, then back here to confirm.
      return redirect_to(payment_page_path(@link.first_lesson.id, return_to: page_path)) if e.code == "card_needs_approval"

      redirect_to page_path
    end

    # GET /l/:code/decline: asks once, "Decline this lesson?". Someone signed out signs in first; a
    # link no longer open goes back to its page.
    def decline_sheet
      @page = LessonLinks::Page.new(@link, current_user, now: Time.current)
      redirect_to page_path unless @page.state == :waiting
    end

    # POST /l/:code/decline
    def decline
      return redirect_to(page_path) unless current_user

      LessonLinks::Decline.new(@link, current_user, now: Time.current, shown: text_param(:shown)).call
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:confirm_error] = e.message unless e.code == "link_closed" && page_now.declined_by_viewer?
      redirect_to(e.code == Shown::CODE ? "#{page_path}/decline" : page_path)
    end

    private

    def find_link
      @link = LessonLink.find_by_code(params[:code])
      not_found unless @link
    end

    def page_now = LessonLinks::Page.new(@link.reload, current_user, now: Time.current)
    def page_path = "/l/#{@link.display_code}"

    # What was typed in the confirm form, for the page shown next.
    def keep_typed
      flash[:learner_name] = text_param(:learner_name).to_s.first(LessonLinks::Confirm::NAME_MAX).presence
      flash[:birth_year] = params[:birth_year].to_s.first(4).presence
      flash[:location_name] = text_param(:location_name).to_s.first(LessonLinks::Form::PLACE_MAX).presence
      flash[:location_detail] = text_param(:location_detail).to_s.first(Places::Choice::DETAIL_MAX).presence
    end
  end
end
