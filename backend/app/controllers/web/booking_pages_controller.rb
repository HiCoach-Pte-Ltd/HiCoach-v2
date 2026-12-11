module Web
  # A coach's booking page, hicoach.app/daniel-reyes (spec, "Booking a lesson" and "Student side,
  # 8 Dec 2026"): the coach's free times, and asking for one or more of them. Anyone sees the page;
  # asking needs a sign-in. An address the coach used before forwards to the current one.
  class BookingPagesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: %i[create place]

    before_action :find_coach
    before_action -> { ask_for_number("/#{@coach.slug}") }

    # GET /:slug?length=90 (the length in minutes; 1 h when there is none)
    def show
      @page = ::Student::BookingPage.new(@coach, current_user, now: Time.current, length: params[:length])
      count_view
    end

    # POST /:slug/place {ticket, session}: the place picked in the booking form, before asking. Answers
    # its address and the coach's distance charge for it, which the form shows and sends back with
    # the request (spec, "A place the student gives on the coach's booking page"). Nothing is saved.
    def place
      unless current_user
        return render(json: { error: { code: "places_sign_in", message: Copy.refusal("places_sign_in") } }, status: :unauthorized)
      end

      pick = ::Places::Chosen.read(@coach, params[:ticket], now: Time.current, session: params[:session])
      render json: { name: pick.name, address: pick.place.address, charge_cents: pick.quote.cents,
                     charge_line: Copy.surcharge_booking_line(@coach, pick.quote, classes: ::Student::BookingPage.classes?(@coach)) }
    rescue Requests::Refused => e
      render json: { error: { code: e.code, message: e.message } }, status: :unprocessable_entity
    end

    # POST /:slug/book {length (minutes), times: [ISO 8601 start], sport_id, repeat,
    # learner_id, child_name, child_birth_year, location_name, place_ticket, place_charge_cents, place_session, location_detail, class_size,
    # court_booker, note}
    def create
      return redirect_to("/#{@coach.slug}") unless current_user

      result = ::Requests::Book.new(current_user, @coach, times: times_param, length: params[:length], now: Time.current,
                                                          sport_id: params[:sport_id],
                                                          repeat: params[:repeat], learner_id: params[:learner_id],
                                                          child_name: params[:child_name], child_birth_year: params[:child_birth_year],
                                                          location_name: params[:location_name], court_booker: params[:court_booker],
                                                          note: params[:note], place_ticket: params[:place_ticket],
                                                          place_charge_cents: params[:place_charge_cents],
                                                          place_session: params[:place_session],
                                                          location_detail: params[:location_detail],
                                                          class_size: params[:class_size]).call
      # The bank wants to approve a hold with them: that page first, then the lesson's own page.
      if result.approve
        return redirect_to(payment_page_path(result.approve.id, return_to: "/home/lessons/#{result.approve.id}"))
      end

      made = result.lessons + result.series
      flash[:notice] = ::Student::BookingPage.sent_notice(@coach, made, weekly: result.series.any?)
      flash[:calendar_offer] = true if ::Student::CalendarPage.offer?(current_user, made)
      redirect_to(result.lessons.one? ? "/home/lessons/#{result.lessons.first.id}" : "/home")
    rescue Requests::Refused => e
      flash[:book_error] = e.message
      # Back to the length they picked.
      redirect_to booking_page_path(@coach.slug, length: params[:length].presence_in(::Requests::Book::LENGTHS.map(&:to_s)))
    end

    private

    # A view of the page, for the coach's Stats (BookingPageView). The visitor is a random number kept
    # in the browser for a year. Coming back to the page after a refused booking isn't a new view.
    def count_view
      return if request.head? || flash[:book_error] || current_user&.id == @coach.user_id || BookingPageView.program?(request.user_agent)

      visitor = cookies[:visitor].to_s[/\A\h{8}(-\h{4}){3}-\h{12}\z/] || SecureRandom.uuid
      cookies[:visitor] = { value: visitor, expires: 1.year, httponly: true, same_site: :lax, secure: request.ssl? }
      @coach.booking_page_views.create!(visitor: visitor, viewed_at: Time.current)
    end

    def find_coach
      @coach = CoachProfile.find_by(slug: params[:slug])
      return if @coach

      old = CoachProfileOldSlug.find_by(slug: params[:slug])
      return redirect_to("/#{old.coach_profile.slug}", status: :moved_permanently) if old && request.get?

      not_found
    end

    # The starts ticked: a Time for each, nil for one that can't be read.
    def times_param
      Array(params[:times]).first(50).map do |value|
        Time.zone.iso8601(value) if value.is_a?(String)
      rescue ArgumentError
        nil
      end
    end
  end
end
