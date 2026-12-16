module Web
  # The student's package link page, hicoach.app/p/CODE (spec, "Payment links" and "Lesson
  # packages"): the package and its price, signing in, and buying it in one click with the saved
  # card; once bought, the credit. When the bank wants to approve the payment with the student,
  # Airwallex's own form on the page does it (setup, then pay): HiCoach's server never receives a
  # card number.
  class PackageLinksController < BaseController
    # Each try opens a payment with Airwallex, so they are limited more tightly than pages.
    TRIES_A_MINUTE = 10

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: :show
    rate_limit to: TRIES_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, name: "package", with: -> { slow_down }, only: :buy
    rate_limit to: TRIES_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, name: "package_form",
               with: -> { render json: { error: Copy.refusal("card_unavailable") }, status: :too_many_requests },
               only: %i[setup pay]

    before_action :find_link
    before_action -> { ask_for_number(page_path) }, only: %i[show buy]
    before_action -> { head :forbidden unless current_user }, only: %i[setup pay]

    # GET /p/:code
    def show
      @page = PackageLinks::Page.new(@link, current_user, now: Time.current)
      # The app opens ?approve=1&auto_renew=0 when the bank wants to approve the payment (web_url of
      # Api::V1::Student::PackageLinksController#buy): it can't set this page's flash.
      @approve = flash[:package_approve].present? || params[:approve] == "1"
      @auto_renew = (flash[:package_auto_renew] || params[:auto_renew]) != "0"
    end

    # POST /p/:code/buy: the one click. The saved card pays, or on a site with payments off nothing does.
    def buy
      return redirect_to(page_path) unless current_user

      purchase.call
      redirect_to page_path
    rescue Requests::Refused => e
      # The bank wants to approve it with the student: the page then shows Airwallex's form.
      if e.code == "package_needs_approval"
        flash[:package_approve] = "1"
        flash[:package_auto_renew] = auto_renew? ? "1" : "0"
      else
        flash[:buy_error] = e.message
      end
      redirect_to page_path
    end

    # POST /p/:code/setup: what Airwallex's form needs to start.
    def setup
      render json: purchase.start
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /p/:code/pay {intent_id}: the form finished; check with Airwallex, take the money, give the credit.
    def pay
      purchase.finish(params[:intent_id])
      render json: { done: true }
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    private

    def find_link
      @link = PackageLink.includes(:package_purchases, package: :sport, coach_profile: :user).find_by_code(params[:code])
      return if @link

      %w[setup pay].include?(action_name) ? head(:not_found) : not_found
    end

    def purchase = Packages::Buy.new(@link, current_user, now: Time.current, auto_renew: auto_renew?)

    # "Renew automatically" is checked unless the student unchecked it.
    def auto_renew? = params[:auto_renew].to_s != "0"

    def page_path = "/p/#{@link.display_code}"

    def unavailable(error)
      Rails.logger.warn("Package page: #{error.message}")
      render json: { error: Copy.refusal("card_hold_unavailable") }, status: :service_unavailable
    end
  end
end
