module Admin
  # Staff sign-in with Google (spec, "Admin panel sign-in"). The page sends Google's token here and
  # reloads; Admin::StaffSignIn decides who gets in.
  class SessionsController < BaseController
    include RequestConnection

    skip_before_action :require_staff
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { connection },
               with: -> { render json: { error: "Too many tries. Wait a minute and try again." }, status: :too_many_requests },
               only: :google

    # The sign-in page itself was open too long, or "Sign out" was pressed on a page that is signed out already.
    rescue_from ActionController::InvalidAuthenticityToken do |error|
      if action_name == "google" then refused "This page was open too long. Load it again, then sign in."
      elsif current_staff then out_of_date(error)
      else redirect_to admin_sign_in_path
      end
    end

    # GET /admin/sign_in
    def new
      redirect_to admin_root_path if current_staff
    end

    # POST /admin/sign_in/google {credential}: the ID token from Sign in with Google. Answers the page to open:
    # the one a form was sent from when the sign-in was gone, else the first.
    def google
      claims = Identity::GoogleToken.verify(params.require(:credential))
      back = session[:staff_back_to]
      sign_in_staff(StaffSignIn.call(claims))
      flash[:alert] = "#{OUT_OF_DATE} Check it, then send it again." if back
      render json: { ok: true, open: back || admin_root_path }
    rescue StaffSignIn::Refused => e
      refused e.message
    rescue Identity::InvalidToken
      refused "That sign-in didn't work. Try again."
    rescue Identity::ProviderUnavailable
      refused Copy.provider_unavailable("google")
    end

    # DELETE /admin/sign_in
    def destroy
      sign_out_staff
      redirect_to admin_sign_in_path
    end

    private

    def refused(message)
      render json: { error: message }, status: :unprocessable_entity
    end
  end
end
