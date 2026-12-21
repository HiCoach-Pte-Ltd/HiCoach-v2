module Web
  # Turning a package's auto-renew off or on from the student's home page (Packages::AutoRenew).
  # Only the student who bought it can.
  class PackageRenewalsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_purchase

    # POST /account/packages/:id/auto_renew_off
    def off
      ::Packages::AutoRenew.off(@purchase)
      done
    end

    # POST /account/packages/:id/auto_renew_on: needs a saved card. A package already used up renews now.
    # Refused, it does nothing: home shows "Add a card to turn it on", or no switch at all.
    def on
      ::Packages::AutoRenew.on(@purchase, current_user, now: Time.current)
      done
    rescue ::Requests::Refused
      redirect_to "/home"
    end

    private

    def find_purchase
      return redirect_to(student_home_page_path) unless current_user

      @purchase = ::Packages::AutoRenew.find(current_user, params[:id])
      not_found unless @purchase
    end

    def done
      flash[:notice] = ::Packages::AutoRenew.notice(@purchase)
      redirect_to "/home"
    end
  end
end
