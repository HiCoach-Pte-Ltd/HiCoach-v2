module Admin
  # Staff extending one batch of a student's credit from the student's page (Admin::ExtendCredit).
  class CreditExtensionsController < BaseController
    # POST /credit_batches/:credit_batch_id/extension {expires_on, reason}
    def create
      batch = CreditBatch.includes(:payer, :sport, coach_profile: :user).find(params[:credit_batch_id])
      to = begin
        Date.iso8601(params[:expires_on].to_s)
      rescue Date::Error
        nil
      end
      ExtendCredit.call(batch, to: to, reason: text_param(:reason), by: current_staff, now: Time.current)
      redirect_to admin_student_path(batch.payer, anchor: "money"),
                  notice: "#{batch.payer.name}'s #{batch.sport.name.downcase} credit with #{batch.coach_profile.user.name} " \
                          "now lasts until #{to.strftime('%a %-d %b %Y')}."
    rescue Refused => e
      redirect_to admin_student_path(batch.payer, anchor: "money"), alert: e.message
    end
  end
end
