module Web
  # The pages students open in a browser: lesson links (hicoach.app/l/CODE) and the coach's booking
  # page. Signed in with a session cookie, not the API's token. Every page is kept out of search
  # engines, and no page's address is passed to other sites: a link to elsewhere sends at most
  # "https://hicoach.app", never the path with the code (spec, "Link addresses"). Older browsers are
  # welcome here (the coach app's modern-browser rule doesn't apply).
  class BaseController < ActionController::Base
    layout "web"

    # Wrong codes and sign-in attempts are slowed down: this many requests a minute from one address.
    REQUESTS_A_MINUTE = 30

    before_action :keep_private
    helper_method :current_user, :google_client_id, :apple_client_id, :apple_return_url, :approval_path

    private

    def keep_private
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      response.headers["Referrer-Policy"] = "strict-origin"
    end

    def current_user
      return @current_user if defined?(@current_user)

      @current_user = session[:user_id] && User.find_by(id: session[:user_id])
      # Signed in before the password was changed (a forgotten-password reset): signed out now.
      @current_user = nil unless session[:password_stamp] == @current_user&.authenticatable_salt
      @current_user&.seen!
      @current_user
    end

    def sign_in(user)
      reset_session
      session[:user_id] = user.id
      session[:password_stamp] = user.authenticatable_salt
      @current_user = user
    end

    def sign_out
      reset_session
      @current_user = nil
    end

    # Someone signed in who hasn't given their WhatsApp number is asked for it before anything else
    # (spec, "Chat, 8 Dec 2026": it is part of signing up). page: where to come back to.
    def ask_for_number(page)
      return unless current_user && current_user.whatsapp_number.blank?

      # A form sent without a number goes back to the page, which then asks.
      if request.post?
        redirect_to page
      else
        render "web/shared/whatsapp_number", locals: { return_to: page }
      end
    end

    def slow_down
      render "web/shared/slow_down", status: :too_many_requests
    end

    def not_found
      render "web/shared/not_found", status: :not_found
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

    # Only an address on this site: "/l/K7QM4-XP2RD", never "//elsewhere" or "https://...".
    def safe_return_path(path)
      path = path.to_s
      path.match?(%r{\A/[A-Za-z0-9/_-]*\z}) && !path.start_with?("//") ? path : nil
    end
  end
end
