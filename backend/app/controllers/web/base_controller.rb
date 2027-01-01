module Web
  # The pages students open in a browser: lesson links (hicoach.app/l/CODE) and the coach's booking
  # page. Signed in with a session cookie, not the API's token. Every page is kept out of search
  # engines, and no page's address is passed to other sites: a link to elsewhere sends at most
  # "https://hicoach.app", never the path with the code (spec, "Link addresses"). Older browsers are
  # welcome here (the coach app's modern-browser rule doesn't apply).
  class BaseController < ActionController::Base
    include TextParams
    include RequestConnection
    include SentAgainOnce
    layout "web"

    # Wrong codes and sign-in attempts are slowed down: this many requests a minute from one visitor.
    REQUESTS_A_MINUTE = 30

    # The pages people open before they sign in. Signed in, each person has the usual count. Signed out, everybody
    # behind a phone network's one address shares one, so it is wider.
    def self.limit_open_pages(**options)
      rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }, if: -> { session[:user_id] }, **options
      rate_limit to: 4 * REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }, unless: -> { session[:user_id] }, **options
    end

    # The tab a signed-in page sits under, of the app's four: :home, :lessons, :messages or :account
    # (layouts/web). A page reached from a tab keeps that tab marked.
    class_attribute :tab, default: :home

    prepend_around_action :leave_unchanged_session
    before_action :keep_private
    before_action :refuse_while_closed
    # The actions whose page comes back with what was picked and why, also while HiCoach is closed. Each asks refuse_closed! itself.
    class_attribute :form_comes_back, default: [], instance_writer: false
    before_action :ask_parent_first
    helper_method :current_user, :return_path_or_home, :google_client_id, :apple_client_id, :apple_return_url, :approval_path, :current_tab,
                  :unread_messages, :told_on_phone?

    # A sign-in to a switched-off account, by any way in, once the person has shown it is theirs:
    # back to the page they came from, which says so beside its sign-in buttons.
    rescue_from ::Identity::Access::Refused do |e|
      flash[:sign_in_error] = e.message
      redirect_to return_path_or_home, status: :see_other
    end

    # A parent removed as they pressed a button of a child's lesson. Its page isn't theirs any more, so Home says it.
    rescue_from ::Family::NotTheirs do |e|
      flash[:error] = e.message
      redirect_to "/home", status: :see_other
    end

    # Said when a page was drawn for another sign-in: they signed in or out in another tab since, so its token is
    # refused and sending from it again never works.
    OUT_OF_DATE = "This page was out of date, so nothing was sent.".freeze

    # Such a page is opened again, saying so. Nothing is sent for them: another person may be signed in now, and what
    # the page showed (a price, a card, a child) was the first one's. reload: the page's script opens it again
    # itself when it sent X-Reopens. Only then is the sentence kept for it, as a chat also asks for things nobody
    # pressed. sent_from: the page's own address (web/shared/_busy_script); without it, or a return address, the
    # page in public/ says to go back.
    rescue_from ActionController::InvalidAuthenticityToken do |e|
      if request.format.json?
        out_of_date if request.headers["X-Reopens"]
        render json: { error: "#{OUT_OF_DATE} Open it again and send it once more.", reload: true }, status: :unprocessable_entity
      elsif (back = safe_return_path(params[:sent_from]) || safe_return_path(params[:return_to]))
        out_of_date
        redirect_to back, status: :see_other
      else
        raise e
      end
    end

    private

    def sent_again = @sent_again ||= ::Student::SentAgain.new(current_user)

    # The session is in a cookie, so an answer that writes it writes all of it, as it was when that request was sent.
    # One that changes nothing leaves the cookie alone: a page asks for several things at once, and one answered late
    # would put back the session from before a sign-in or a booking.
    # shortcut: an answer to a refused request (rescue_from) still writes it, add it there if one is found to come late.
    def leave_unchanged_session
      before = session.to_hash.deep_dup
      yield
      commit_csrf_token(request) # Rails puts a new page's form token in the session only after this
      return if session.to_hash != before || session.key?("flash") || request.flash_hash.present? || cookie_renewed?

      request.session_options[:skip] = true
    end

    # Rails read a cookie of an old secret or format, and has today's ready to send in its place.
    def cookie_renewed? = Rails.application.config.session_options[:key].then { |name| request.cookie_jar[name] != request.cookies[name] }

    # What the page says once it is open again.
    def out_of_date = flash[:out_of_date] = "#{OUT_OF_DATE} #{current_user ? "Check it" : "Sign in"}, then send it again."

    def keep_private
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      response.headers["Referrer-Policy"] = "strict-origin"
    end

    # Find a coach and a coach's booking page: search engines may list them (Joshua, 21 Dec 2026), at the page's
    # plain address. Only on hicoach.app: the test site has made-up coaches.
    def open_to_search(path)
      return unless WebAddress.base == WebAddress::DEFAULT

      response.headers.delete("X-Robots-Tag")
      @open_to_search = WebAddress.url(path)
    end

    # HiCoach is closed for a short while: nothing new starts (Paused).
    def refuse_while_closed
      return if form_comes_back.include?(action_name)
      return unless Paused.refuses?(controller_path, action_name) { current_user }
      @closed_line = Paused.line(controller_path, action_name)
      return render(json: { error: @closed_line }, status: :service_unavailable) if request.format.json?

      render "web/shared/closed", status: :service_unavailable
    end

    # For the actions in form_comes_back: a closed HiCoach is refused like anything else wrong with the form.
    def refuse_closed!
      raise ::Requests::Refused.new(Paused::CODE, Paused::LINE) if Paused.refuses?(controller_path, action_name) { current_user }
    end

    # Who the limits count: a signed-in person by themselves, as the app's API does, and anyone else by their connection
    # (RequestConnection). A phone network puts many people behind one address, and they shouldn't use up each other's.
    def visitor = session[:user_id] || connection

    def current_tab = tab

    # The chat messages the signed-in person hasn't read, for the number on Messages, as the app shows it.
    def unread_messages = @unread_messages ||= ::Chat::Unread.total_for_person(current_user)

    # Whether a notice to the signed-in person reaches a phone. With none, what is only pushed never reaches them.
    def told_on_phone? = ::Push.phones(current_user).exists?

    def current_user
      return @current_user if defined?(@current_user)

      @current_user = session[:user_id] && EndedWebSignIn.person(session[:user_id], session)
      # Signed in before the account was switched off or closed: signed out now, and told why by the sign-in buttons.
      # Before the password is looked at, which closing an account takes away.
      if @current_user && ::Identity::Access.refused?(@current_user)
        sentence = ::Identity::Access.sentence(@current_user)
        sign_out
        flash.now[:sign_in_error] = sentence
      end
      # Signed in before the password was changed (a forgotten-password reset): signed out now.
      @current_user = nil unless session[:password_stamp] == @current_user&.authenticatable_salt
      # Signed in before the account was switched off, and it is on again: that sign-in stays ended.
      @current_user = nil if @current_user && session[:access_stamp] != ::Identity::Access.stamp(@current_user)
      @current_user&.seen!
      @current_user
    end

    # Nobody is signed in to an account that can't be used, whichever way in led here.
    # way: how, for the security log (SecurityEvent::WAYS).
    def sign_in(user, way:)
      ::Identity::Access.check!(user)
      Paused.check_sign_in!(user)
      SecurityEvent.signed_in(user, way: way, place: "web")
      find_from = session[:find_from]
      EndedWebSignIn.add(session)
      reset_session
      # The way back to Find a coach from a coach's page (BookingPagesController), found before signing in.
      session[:find_from] = find_from if find_from
      session[:user_id] = user.id
      session[:password_stamp] = user.authenticatable_salt
      session[:access_stamp] = ::Identity::Access.stamp(user)
      @current_user = user
    end

    # The browser drops the pages it kept too, or the next person on a shared computer reads them by going Back.
    def sign_out
      reset_session
      response.headers["Clear-Site-Data"] = '"cache"'
      @current_user = nil
    end

    # Someone signed in who hasn't given their WhatsApp number is asked for it before anything else
    # (spec, "Chat, 8 Dec 2026": it is part of signing up). page: where to come back to.
    # A login moved from v1 without a name is asked for one first (v1 findings, 9.14), and one of a student
    # under 18 for a parent before that (Identity::ParentTakesOver).
    def ask_for_number(page)
      return unless ask_first

      flash.keep(:notice) # what the page would have said is still to be read there, after the answer
      # A form sent before answering goes back to the page, which then asks.
      if request.post?
        redirect_to page
      else
        render ask_first, formats: [ :html ], locals: { return_to: page }
      end
    end

    # The login of one of the old app's students under 18: every page asks for a parent before anything else
    # (Identity::ParentTakesOver). Left out where somebody signs in or out or answers it.
    def ask_parent_first
      ask_for_number(request.get? || request.head? ? request.path : return_path_or_home) if current_user&.parent_needed
    end

    # The page that asks it, nil when nothing is missing.
    def ask_first
      if current_user&.parent_needed then "web/shared/parent_takes_over"
      elsif current_user&.name_needed then "web/shared/your_name"
      # Not on the rehearsal site, where the import takes everybody's number away.
      elsif current_user && current_user.whatsapp_number.blank? && !RehearsalSite.on? then "web/shared/whatsapp_number"
      end
    end

    def slow_down
      render "web/shared/slow_down", status: :too_many_requests
    end

    # words: other words than a coach's link's (web/shared/not_found).
    def not_found(**words)
      render "web/shared/not_found", status: :not_found, locals: words
    end

    # A coach's page at an address nobody has, or of a coach whose account was switched off, also since the page was
    # opened. One sentence for all, so nobody is told which. Recommended: Claude's choice, 24 Dec 2026.
    def no_coach_here
      not_found(title: "This link doesn't work", line: "It may be mistyped, or not open any more.", way_on: [ "/explore", ::Explore::Words::TITLE ])
    end

    # A lesson, package or payment that isn't the signed-in login's: most often opened from an email or a message
    # with another account. The words of the app's API (Copy.refusal, "lesson_not_yours").
    def not_yours(what)
      not_found(title: "This #{what} isn't one of yours", line: "If it was booked with another account, sign in with that one.")
    end

    # The Google web client id (one of GOOGLE_CLIENT_IDS) and the Apple Services ID (one of
    # APPLE_CLIENT_IDS) the sign-in buttons use; a button is hidden while its id isn't set.
    def google_client_id = ENV["GOOGLE_WEB_CLIENT_ID"].presence
    def apple_client_id = ENV["APPLE_WEB_CLIENT_ID"].presence

    # The return address registered with Apple for the web (Apple answers the popup through it).
    def apple_return_url = WebAddress.url("auth/apple")

    # "Approve your payment" for a lesson, or for a place in a group class.
    def approval_path(subject, **query)
      subject.is_a?(GroupClassPlace) ? class_payment_page_path(subject.id, **query) : payment_page_path(subject.id, **query)
    end

    # Where a page goes back to: the return address it was given, or else the student's Home. Not "/",
    # which is the website on hicoach.app and isn't there at all on the test site (found 12 Dec 2026).
    def return_path_or_home = safe_return_path(params[:return_to]) || student_home_page_path

    # A page only its own person sees, opened signed out (a lesson's link in an email or a calendar): Home has the
    # sign-in buttons and goes on to the page. A line for them (a wrong password, an account switched off) goes along.
    def go_sign_in
      flash.keep
      redirect_to(request.get? || request.head? ? student_home_page_path(return_to: request.fullpath) : student_home_page_path)
    end

    # Only an address on this site: "/l/K7QM4-XP2RD", never "//elsewhere" or "https://...". It may keep an
    # encoded query, as Find a coach's filters are ("/explore?sport=tennis&tags=kid_friendly"; slice 11,
    # piece 7), whose characters can't lead off the site.
    def safe_return_path(path)
      path = path.to_s
      path.match?(%r{\A/[A-Za-z0-9/_-]*(?:\?[A-Za-z0-9_.+%&=-]*)?\z}) && !path.start_with?("//") ? path : nil
    end
  end
end
