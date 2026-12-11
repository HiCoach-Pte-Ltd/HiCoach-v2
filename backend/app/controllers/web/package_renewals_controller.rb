module Web
  # Turning a package's auto-renew off or on from the student's home page (spec, "Lesson packages":
  # they can turn it off at any time, and turn on a package bought before auto-renew was built).
  # Only the student who bought it can.
  class PackageRenewalsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_purchase

    # POST /account/packages/:id/auto_renew_off
    def off
      @purchase.update!(auto_renew: false)
      done("won't renew automatically")
    end

    # POST /account/packages/:id/auto_renew_on: needs a saved card. A package already used up renews now.
    def on
      return done(nil) unless current_user.usable_card(Credits.today(Time.current)) && Packages::Renew.switchable?(@purchase, now: Time.current)

      @purchase.update!(auto_renew: true)
      RenewPackageJob.perform_later(@purchase.id)
      done("renews automatically")
    end

    private

    def find_purchase
      return redirect_to("/") unless current_user

      @purchase = PackagePurchase.paid.find_by(id: params[:id].to_s, payer_id: current_user.id)
      not_found unless @purchase
    end

    def done(what)
      flash[:notice] = "Your #{Copy.package_title(@purchase.hours, @purchase.sport.name)} #{what}." if what
      redirect_to "/home"
    end
  end
end
