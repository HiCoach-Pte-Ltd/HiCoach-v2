module Web
  # A coach's booking page, hicoach.app/daniel-reyes (spec, "Booking a lesson" and "Student side,
  # 8 Dec 2026"): the coach's free times, and asking for one or more of them. Anyone sees the page;
  # asking needs a sign-in. An address the coach used before forwards to the current one.
  class BookingPagesController < BaseController
    self.form_comes_back = %w[create package]
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }, only: %i[create place package]
    # The custom time asks the server each time the day, start or end changes: its own count, so
    # trying times never stops the booking itself.
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down },
               only: %i[custom check keep], name: "custom"
    # The money line is asked for again as starts are picked: its own count too.
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down },
               only: :money, name: "money"
    # Opening the page asks for the other three lengths, and each change of length asks again: its own count,
    # four for each page a person could open.
    rate_limit to: 4 * REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down },
               only: :times, name: "times"
    # So the reviews can't be read in bulk, as Find a coach can't.
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down },
               only: :reviews, name: "reviews"

    before_action :find_coach
    before_action :remember_find
    before_action -> { ask_for_number(%w[packages package].include?(action_name) ? "/#{@coach.slug}/packages" : "/#{@coach.slug}") }

    # GET /:slug?length=90&wanted=2026-12-16T19:00:00+08:00 (the length in minutes; 1 h when there is none; wanted: a time,
    # or times, the person couldn't have, for the suggested ones). With a custom time
    # (?day=2026-12-16&starts=06:00&minutes=75) the form asks for it in place of the starts; a time
    # that can't be asked for goes back to the custom time page, which says why.
    def show
      if params.key?(:day)
        @custom = custom_page
        unless @custom.open? && @custom.picked? && @custom.free?
          flash.keep
          return redirect_to(@custom.time_path)
        end
      end
      @page = ::Student::BookingPage.new(@coach, current_user, now: Time.current, length: params[:length],
                                                                  wanted: read_times(params[:wanted]).compact, find_path: find_path)
      open_to_search(@coach.slug) if ::Explore::Listed.shown?(@coach, Time.current)
      # The way to change a declined card is by its message, and the picks are there again after it.
      flash.keep(:book_kept) if flash[:book_card_declined]
      # Coming back from the custom time isn't a new view.
      count_view unless @custom
    end

    # GET /:slug/times?length=90&wanted=...: the parts of the page that depend on the length, which the page puts in
    # place as the length changes. Not a new view of the page.
    def times
      page = ::Student::BookingPage.new(@coach, current_user, now: Time.current, length: params[:length],
                                                              wanted: read_times(params[:wanted]).compact)
      state = page.state
      return head(:not_found) unless %i[open signed_out].include?(state)

      render partial: "length_parts", locals: { page: page, pick: state == :open }
    end

    # GET /:slug/reviews?page=2 (spec, "Find a coach, 14 Dec 2026"): every review of the coach that shows,
    # 20 a page. A page past the last goes back to the first.
    def reviews
      @page = ::Student::ReviewsPage.new(@coach, current_user, page: params[:page], now: Time.current)
      redirect_to(@page.path) if @page.past_the_end?
    end

    # GET /:slug/packages (spec, "Buying a package from the coach's booking page"): the coach's packages on
    # offer, which "Buy a package" on the booking page opens. Anyone sees them; picking one needs a sign-in.
    def packages
      @offered = ::PackageLinks::Offered.new(@coach, current_user, now: Time.current)
    end

    # POST /:slug/packages/:id: the package picked. It opens its package link page, hicoach.app/p/CODE, through
    # a link of the login's own, where it is bought as one the coach sent (Web::PackageLinksController). Its way back
    # is this list, through a refused Buy or the card page, until the person is on Home again (HomeController).
    def package
      offered = ::PackageLinks::Offered.new(@coach, current_user, now: Time.current)
      return redirect_to(offered.path) unless current_user

      refuse_closed!
      link = offered.link_for(params[:id])
      session[:packages_of] = [ link.code, offered.path ]
      redirect_to "/p/#{link.display_code}"
    rescue Requests::Refused => e
      flash[:package_error] = e.message
      redirect_to offered.path
    end

    # GET /:slug/custom?day=&starts=&minutes= (spec, "A custom time, 11 Dec 2026"): the day, the start
    # and the end, and whether the coach is free then. Only for someone who can book here now, while
    # the coach takes custom times. What was filled in on the booking form waits for "Next" (keep, create).
    def custom
      @custom = custom_page
      return flash.keep(:book_kept) if @custom.open?

      flash.keep
      redirect_to("/#{@coach.slug}")
    end

    # POST /:slug/custom?day=&minutes= (starts too, for "Change the time"): "Custom time" pressed on the booking
    # form, so who the lesson is for, the note and the rest are there again after "Next". The starts ticked are not:
    # a custom time is asked for in place of them.
    def keep
      flash[:book_kept] = keep_picks.except("times")
      redirect_to custom_page.time_path
    end

    # GET /:slug/custom/check?day=&starts=&minutes=: the same page's form part for that time, which
    # the page puts in place as the time changes. Nothing is saved.
    def check
      @custom = custom_page
      return head(:not_found) unless @custom.open?

      render partial: "custom_panel", locals: { custom: @custom }
    end

    # GET /:slug/money?times[]=&length=&sport_id=&repeat=&class_size=&place_ticket=&place_charge_cents=&promo_code=&learner_id=
    # (or day, starts and minutes for a custom time): the line above "Book now" about the money and
    # cancelling, from what Requests::Book would hold for that request, after what a promo code typed would
    # take off or why it can't be used. The page puts it in place as the form changes. Nothing is saved.
    def money
      now = Time.current
      page = ::Student::BookingPage.new(@coach, current_user, now: now)
      return head(:not_found) unless page.state == :open

      book = ::Requests::Book.new(current_user, @coach, times: times_param, length: params[:length], now: now, custom: custom_param,
                                                        sport_id: params[:sport_id], repeat: params[:repeat], class_size: params[:class_size],
                                                        place_ticket: params[:place_ticket], place_charge_cents: params[:place_charge_cents],
                                                        promo_code: text_param(:promo_code), learner_id: params[:learner_id])
      render partial: "money", locals: { line: money_words(page, book), shown_cents: book.shown_cents, card_needed: page.card_needed?(book) }
    end

    # POST /:slug/place {ticket, session}: the place picked in the booking form, before asking. Answers
    # its address and the coach's distance charge for it, which the form shows and sends back with
    # the request (spec, "A place the student gives on the coach's booking page"). Nothing is saved.
    def place
      unless current_user
        return render(json: { error: { code: "places_sign_in", message: Copy.refusal("places_sign_in") } }, status: :unauthorized)
      end

      pick = ::Places::Chosen.read(@coach, params[:ticket], by: current_user, now: Time.current, session: params[:session])
      render json: { name: pick.name, address: pick.place.address, charge_cents: pick.quote.cents, shown: ::Requests::Book.place_shown(@coach),
                     charge_line: Copy.surcharge_booking_line(@coach, pick.quote, classes: ::Student::BookingPage.classes?(@coach)) }
    rescue Requests::Refused => e
      render json: { error: { code: e.code, message: e.message } }, status: :unprocessable_entity
    end

    # POST /:slug/book {length (minutes), times: [ISO 8601 start], sport_id, repeat,
    # learner_id, child_name, child_birth_year, location_name, place_ticket, place_charge_cents, place_session, location_detail, class_size,
    # court_booker, title, note, promo_code, shown_cents (what the money line said the card pays), shown and
    # place_shown (what the page said of the coach's rules and of the distance charge)}; for a custom time
    # {day, starts, minutes} in place of length and times.
    def create
      return redirect_to("/#{@coach.slug}") unless current_user

      refuse_closed!
      book = ::Requests::Book.new(current_user, @coach, times: times_param, length: params[:length], now: Time.current,
                                                          custom: custom_param,
                                                          sport_id: params[:sport_id],
                                                          repeat: params[:repeat], learner_id: params[:learner_id],
                                                          child_name: text_param(:child_name), child_birth_year: params[:child_birth_year],
                                                          location_name: text_param(:location_name), court_booker: text_param(:court_booker),
                                                          title: text_param(:title), note: text_param(:note), place_ticket: params[:place_ticket],
                                                          place_charge_cents: params[:place_charge_cents],
                                                          place_session: params[:place_session],
                                                          location_detail: text_param(:location_detail),
                                                          class_size: params[:class_size], promo_code: text_param(:promo_code), again: true,
                                                          shown_cents: params[:shown_cents], shown: text_param(:shown),
                                                          place_shown: text_param(:place_shown))
      result = book.call
      made = result.lessons + result.series
      flash[:sent] = ::Student::BookingPage.sent(@coach, made, weekly: result.series.any?, card: params[:card_added].present?,
                                                                phone: told_on_phone?, at: result.lessons.one? ? "here and on Home" : "here")
      flash[:calendar_offer] = true if ::Student::CalendarPage.offer?(current_user, made)
      # The bank wants to approve a hold with them: that page first (which keeps the flash), then the lesson's own page.
      if result.approve
        return redirect_to(payment_page_path(result.approve.id, return_to: "/home/lessons/#{result.approve.id}"))
      end

      redirect_to(result.lessons.one? ? "/home/lessons/#{result.lessons.first.id}" : "/home")
    rescue Requests::Refused => e
      return ask_for_card(book) if e.code == "card_needed"

      flash[:book_error] = e.message
      flash[:book_card_declined] = true if e.code == "card_declined"
      flash[:book_kept] = keep_picks
      # A custom time that can't be had: back to picking it.
      return redirect_to(custom_page.time_path) if custom_param && CUSTOM_TIME_REFUSED.include?(e.code)

      # Else to the form as it was sent, at the field the reason is about.
      flash[:book_error_at] = field = ::Student::BookingPage::REFUSED_FIELDS[e.code]
      return redirect_to([ custom_page.form_path, field ].compact.join("#")) if custom_param

      # A start gone meanwhile: the page suggests others near it.
      wanted = times_param.compact.first(::Requests::Book::MAX_TIMES).map(&:iso8601) if e.code == "slot_not_offered"
      redirect_to booking_page_path(@coach.slug, length: params[:length].presence_in(::Requests::Book::LENGTHS.map(&:to_s)), wanted: wanted, anchor: field)
    end

    # GET /:slug/book: a browser that opens the card step's address again (create, with no card yet) without the form,
    # or that step opened again by its script as it was out of date: the booking page says so.
    def book
      flash.keep
      redirect_to "/#{@coach.slug}"
    end

    private

    # The refusals of a custom time that are about the time itself.
    CUSTOM_TIME_REFUSED = %w[slot_not_offered book_custom_off book_custom_time book_asked_already].freeze

    # What the promo code typed takes off, what a weekly lesson costs and the money line, for the request as it stands.
    def money_words(page, book) = [ book.promo_line, page.weekly_price_line(book), page.request_money_line(book) ].compact.join(" ")

    # The times are picked and only a card is missing: "Your card", which sends this same form again once the card
    # is saved. Nothing is kept on the server, and the request is checked afresh when it goes out.
    def ask_for_card(book)
      page = ::Student::BookingPage.new(@coach, current_user, now: Time.current, length: params[:length])
      @page = ::Student::CardPage.new(current_user, now: Time.current)
      @return_to = custom_param ? custom_page.form_path : "#{page.path}?length=#{page.length}"
      @asking = { path: page.book_path, line: page.asking_line, credit_with: page.credit_with(book), sending: page.asking_sending, steps: page.steps(book),
                  times: page.asking_times(book.asked, weekly: params[:repeat].present?),
                  money: money_words(page, book),
                  fields: params.permit(*KEPT, :length, :day, :starts, :minutes, times: []).to_h.merge("card_added" => "1", "shown_cents" => page.asking_shown_cents(book) || params[:shown_cents],
                                                                                                          "shown" => ::Requests::Book.shown(@coach)) }
      # Going back by the page's own link finds the picks as they were.
      flash[:book_kept] = keep_picks
      render "web/cards/show"
    end

    # What the form sent that the page puts back after a refusal: the starts ticked, who it is for, the
    # switch, the place, the court and the note.
    KEPT = %w[sport_id repeat learner_id child_name child_birth_year class_size court_booker location_name location_detail
              place_ticket place_charge_cents place_shown place_session title note promo_code].freeze
    # The typed words, left out when keeping them would make the session cookie too big.
    KEPT_TYPED = %w[child_name location_name location_detail place_ticket place_charge_cents place_shown place_session title note].freeze
    KEPT_BYTES = 1500

    # shortcut: kept in the session cookie, so long typed words (over KEPT_BYTES) are dropped rather than
    # risk the cookie's 4 KB; move this to the server's cache if people lose long notes.
    def keep_picks
      # A choice is a short value; typed words are at most a note's length (the service refuses longer).
      kept = KEPT.filter_map do |name|
        [ name, params[name].first(KEPT_TYPED.include?(name) ? ::Requests::Book::NOTE_MAX : 40) ] if params[name].is_a?(String)
      end.to_h
      times = Array(params[:times]).grep(String).uniq.first(::Requests::Book::MAX_TIMES).map { _1.first(40) }
      kept["times"] = times if times.any?
      kept.to_json.bytesize > KEPT_BYTES ? kept.except(*KEPT_TYPED) : kept
    end

    def custom_page
      ::Student::CustomTimePage.new(@coach, current_user, now: Time.current, day: params[:day], starts: params[:starts], minutes: params[:minutes])
    end

    # The custom time sent, as Requests::Book reads it; nil when there is none.
    def custom_param
      { day: params[:day], starts: params[:starts], minutes: params[:minutes] } if params.key?(:day)
    end

    # A view of the page, for the coach's Stats (BookingPageView). The visitor is a random number kept
    # in the browser for a year. Coming back to the page after a refused booking isn't a new view.
    def count_view
      return if request.head? || flash[:book_error] || current_user&.id == @coach.user_id || BookingPageView.program?(request.user_agent)

      visitor = cookies[:visitor].to_s[/\A\h{8}(-\h{4}){3}-\h{12}\z/] || SecureRandom.uuid
      cookies[:visitor] = { value: visitor, expires: 1.year, httponly: true, same_site: :lax, secure: request.ssl? }
      @coach.booking_page_views.create!(visitor: visitor, viewed_at: Time.current)
    end

    # Find a coach's cards say which filters the person came with (?from=/explore?sport=tennis). Kept for this
    # coach, so the way back survives another length or a refused booking, until the person is on Home again
    # (HomeController) or signs out; signing in keeps it.
    def remember_find
      from = safe_return_path(params[:from])
      session[:find_from] = [ @coach.slug, from ] if from&.match?(%r{\A/explore(\?|\z)})
    end

    def find_path
      slug, path = session[:find_from]
      path if slug == @coach.slug
    end

    # A coach whose account is switched off is not found, like one who doesn't exist (Identity::Access).
    def find_coach
      @coach = CoachProfile.find_by(slug: params[:slug])
      old = CoachProfileOldSlug.find_by(slug: params[:slug])&.coach_profile unless @coach
      # A coach whose account is switched off is not found, by any address and before any forwarding.
      return no_coach_here unless [ @coach, old ].compact.any? { ::Identity::Access.bookable?(_1) }
      return if @coach
      if request.get? || request.head?
        return redirect_to("/#{old.slug}#{"/reviews" if action_name == "reviews"}", status: :moved_permanently)
      end

      no_coach_here
    end

    # The starts ticked: a Time for each, nil for one that can't be read.
    def times_param = read_times(params[:times])

    def read_times(values)
      Array(values).first(50).map do |value|
        Time.zone.iso8601(value) if value.is_a?(String)
      rescue ArgumentError
        nil
      end
    end
  end
end
