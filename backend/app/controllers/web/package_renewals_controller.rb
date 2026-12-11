module Web
  # Turning off a package's auto-renew from the student's home page (spec, "Lesson packages":
  # they can turn it off at any time). Only the student who bought it can.
  class PackageRenewalsController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    # POST /account/packages/:id/auto_renew_off
    def off
      return redirect_to("/") unless current_user

      purchase = PackagePurchase.paid.find_by(id: params[:id].to_s, payer_id: current_user.id)
      return not_found unless purchase

      purchase.update!(auto_renew: false)
      flash[:notice] = "Your #{Copy.package_title(purchase.hours, purchase.sport.name)} won't renew automatically."
      redirect_to "/home"
    end
  end
end
