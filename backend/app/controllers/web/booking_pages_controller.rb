module Web
  # A coach's booking page, hicoach.app/daniel-reyes (spec, "Booking a lesson" and "Student side,
  # 8 Dec 2026"): the coach's free times, and asking for one or more of them. Anyone sees the page;
  # asking needs a sign-in. An address the coach used before forwards to the current one.
  class BookingPagesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: :create

    before_action :find_coach
    before_action -> { ask_for_number("/#{@coach.slug}") }

    # GET /:slug
    def show
      @page = ::Student::BookingPage.new(@coach, current_user, now: Time.current)
    end

    # POST /:slug/book {times: [ISO 8601], sport_id, repeat, learner_id, child_name, child_birth_year,
    # location_name, court_booker, note}
    def create
      return redirect_to("/#{@coach.slug}") unless current_user

      result = ::Requests::Book.new(current_user, @coach, times: times_param, now: Time.current, sport_id: params[:sport_id],
                                                          repeat: params[:repeat], learner_id: params[:learner_id],
                                                          child_name: params[:child_name], child_birth_year: params[:child_birth_year],
                                                          location_name: params[:location_name], court_booker: params[:court_booker],
                                                          note: params[:note]).call
      # The bank wants to approve a hold with them: that page first, then the lesson's own page.
      if result.approve
        return redirect_to(payment_page_path(result.approve.id, return_to: "/home/lessons/#{result.approve.id}"))
      end

      made = result.lessons + result.series
      flash[:notice] = ::Student::BookingPage.sent_notice(@coach, made, weekly: result.series.any?)
      redirect_to(result.lessons.one? ? "/home/lessons/#{result.lessons.first.id}" : "/home")
    rescue Requests::Refused => e
      flash[:book_error] = e.message
      redirect_to "/#{@coach.slug}"
    end

    private

    def find_coach
      @coach = CoachProfile.find_by(slug: params[:slug])
      return if @coach

      old = CoachProfileOldSlug.find_by(slug: params[:slug])
      return redirect_to("/#{old.coach_profile.slug}", status: :moved_permanently) if old && request.get?

      not_found
    end

    # The times ticked: a Time for each, nil for one that can't be read.
    def times_param
      Array(params[:times]).first(50).map do |value|
        Time.zone.iso8601(value) if value.is_a?(String)
      rescue ArgumentError
        nil
      end
    end
  end
end
