module Admin
  # Staff sign-in with Google (spec, "Admin panel sign-in"). The page sends Google's token here and
  # reloads; Admin::StaffSignIn decides who gets in.
  class SessionsController < BaseController
    include RequestConnection

    skip_before_action :require_staff
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { connection },
               with: -> { render json: { error: "Too many tries. Wait a minute and try again." }, status: :too_many_requests },
               only: :google

    # GET /admin/sign_in
    def new
      redirect_to admin_root_path if current_staff
    end

    # POST /admin/sign_in/google {credential}: the ID token from Sign in with Google.
    def google
      claims = Identity::GoogleToken.verify(params.require(:credential))
      sign_in_staff(StaffSignIn.call(claims))
      render json: { ok: true }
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
