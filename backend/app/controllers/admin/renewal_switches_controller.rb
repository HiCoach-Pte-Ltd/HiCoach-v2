module Admin
  # "Renewals" (RenewalSwitch): whether packages renew by themselves, and each time they did. All staff read it; those
  # who approve payouts turn it on and off.
  class RenewalSwitchesController < BaseController
    def index
      @standing = RenewalSwitch.standing.first
      @past = RenewalSwitch.where.not(ended_at: nil).includes(:started_by, :ended_by).order(started_at: :desc).limit(50)
      @approver = StaffMember.approves_payouts?(current_staff)
      @reason = text_param(:reason)
      @chosen = ::Packages::Renew.chosen_count(now: Time.current)
    end

    # POST /admin/renewal_switches {reason}
    def create
      RenewalSwitches.turn_on!(staff: current_staff, reason: text_param(:reason), now: Time.current)
      redirect_to admin_renewal_switches_path, notice: "Automatic renewal is on."
    rescue Refused => e
      show_again(e.message)
    end

    # DELETE /admin/renewal_switches/standing
    def destroy
      RenewalSwitches.turn_off!(staff: current_staff, now: Time.current)
      redirect_to admin_renewal_switches_path, notice: "Automatic renewal is off."
    rescue Refused => e
      redirect_to admin_renewal_switches_path, alert: e.message
    end
  end
end
