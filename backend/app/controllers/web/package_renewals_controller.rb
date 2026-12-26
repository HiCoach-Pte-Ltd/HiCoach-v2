module Web
  # Turning a package's auto-renew off or on from the student's home page (Packages::AutoRenew).
  # Only the student who bought it can.
  class PackageRenewalsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action :find_purchase

    # POST /account/packages/:id/auto_renew_off
    def off
      ::Packages::AutoRenew.off(@purchase)
      done
    end

    # POST /account/packages/:id/auto_renew_on: needs a saved card. A package already used up renews now.
    # Refused, it does nothing: home shows "Add a card to turn it on", or no switch at all. shown_cents: what the
    # button said is paid now. When that isn't what it would take, nothing is turned on and home says the price.
    def on
      done(buying_cents: ::Packages::AutoRenew.on(@purchase, current_user, now: Time.current, shown_cents: params[:shown_cents], shown: text_param(:shown)))
    rescue ::Requests::Refused => e
      flash[:notice] = e.message if e.code == "renew_price_not_shown"
      redirect_to "/home"
    end

    private

    def find_purchase
      return go_sign_in unless current_user

      @purchase = ::Packages::AutoRenew.find(current_user, params[:id])
      not_yours("package") unless @purchase
    end

    def done(buying_cents: nil)
      flash[:notice] = ::Packages::AutoRenew.notice(@purchase, buying_cents: buying_cents)
      redirect_to "/home"
    end
  end
end
