module Web
  # The student's package link page, hicoach.app/p/CODE (spec, "Payment links" and "Lesson
  # packages"): the package and its price, signing in, and buying it in one click with the saved
  # card; once bought, the credit. When the bank wants to approve the payment with the student,
  # Airwallex's own form on the page does it (setup, then pay): HiCoach's server never receives a
  # card number.
  class PackageLinksController < BaseController
    self.form_comes_back = %w[buy]
    # Each try opens a payment with Airwallex, so they are limited more tightly than pages.
    TRIES_A_MINUTE = 10

    limit_open_pages only: %i[show promo card]
    rate_limit to: TRIES_A_MINUTE, within: 1.minute, by: -> { visitor }, name: "package", with: -> { slow_down }, only: :buy
    rate_limit to: TRIES_A_MINUTE, within: 1.minute, by: -> { visitor }, name: "package_form",
               with: -> { render json: { error: Copy.refusal("slow_down") }, status: :too_many_requests },
               only: %i[setup paynow pay]

    before_action :find_link
    before_action -> { ask_for_number(page_path) }, only: %i[show buy promo card]
    before_action -> { head :forbidden unless current_user }, only: %i[setup paynow pay]
    helper_method :page_with, :packages_path

    # GET /p/:code?promo_code=&auto_renew=0: with the promo code typed (promo, below), what it takes off or
    # why it can't be used, before anything is paid.
    def show
      # The app opens ?approve=1&auto_renew=0&promo_code= when the bank wants to approve the payment (web_url
      # of Api::V1::Student::PackageLinksController#buy): it can't set this page's flash.
      @page = PackageLinks::Page.new(@link, current_user, now: Time.current, promo_code: flash[:package_promo_code] || text_param(:promo_code))
      @approve = flash[:package_approve].present? || params[:approve] == "1"
      chosen = flash[:package_auto_renew] || text_param(:auto_renew).presence
      @auto_renew = @page.offers_renewal? && (chosen ? chosen != "0" : @page.auto_renew_starts_on?)
      # Pay was pressed with credit of the package left, just after buying it, or on a page older than their last purchase: the buy box asks "Buy another?".
      @asking = flash[:package_another].present? && @page.ask_another?
      # For the bank's approval step, as Pay was sent it.
      @have = flash[:package_have] || text_param(:have_minutes)
      @latest = flash[:package_latest] || text_param(:latest_purchase)
    end

    # POST /p/:code/promo {promo_typed, auto_renew}: "Apply" beside the promo code. Nothing is bought or
    # counted: the page opens again at its buy box with the code read and the box as it was.
    def promo
      redirect_to "#{page_with(text_param(:promo_typed))}#buy"
    end

    # POST /p/:code/card {promo_code, auto_renew}: "Change" beside the card. The card page, which comes back to this
    # page with the code still applied and the box as it was.
    def card
      redirect_to card_page_path(return_to: page_with(text_param(:promo_code)))
    end

    # POST /p/:code/buy {promo_code, auto_renew, shown_cents, shown, shown_card, latest_purchase, have_minutes}: the one click. The saved card pays, or on a site with
    # payments off nothing does. promo_code is the code that was applied and shown_cents the price the page was drawn
    # with, so the price paid is the price the button showed: what is typed in the code's box (promo_typed) and not
    # applied is not read here, and a price that changed since is refused (the page opens again with the new one). So is
    # a change in how long the credit lasts (shown), and another card than the page named (shown_card).
    # have_minutes is only there once the box has asked "Buy another?" (Packages::Buy::HAVE_SOME).
    def buy
      return redirect_to(page_path) unless current_user

      refuse_closed!
      purchase.call
      redirect_to page_path
    rescue Requests::Refused => e
      # Pressed twice as HiCoach closed: the first press bought it, and the page says so.
      return redirect_to(page_path) if e.code == Paused::CODE && PackageLinks::Page.new(@link, current_user, now: Time.current).state == :bought

      # The bank wants to approve it with the student: the page then shows Airwallex's form.
      if e.code == "package_needs_approval"
        approve_next
        return redirect_to(page_path)
      end
      if e.code == Packages::Buy::HAVE_SOME
        ask_next
        return redirect_to("#{page_path}#buy")
      end
      flash[:buy_error] = e.message
      flash[:buy_card_declined] = true if e.code == "package_card_declined"
      # A code that can't be used is taken out, so the button says what the next press pays.
      # What renewing takes may be what changed: a ticked box is then as on a new page (Page#auto_renew_starts_on?).
      params.delete(:auto_renew) if e.code == Shown::CODE && auto_renew?
      redirect_to page_with(e.code == "promo_code" ? nil : text_param(:promo_code))
    end

    # POST /p/:code/setup {promo_code, auto_renew, shown_cents, shown}: what Airwallex's form needs to start. When the price
    # is no longer the one the step was drawn with, reload says to open the page again: it comes back at this step
    # with the new price and why.
    def setup = open_form(purchase) { approve_next }

    # POST /p/:code/paynow {promo_code, auto_renew, shown_cents, shown}: as setup, for the PayNow code in the buy box.
    def paynow = open_form(purchase(Packages::PayNow), sorry: "paynow_unavailable")

    # POST /p/:code/pay {intent_id}: the form finished; check with Airwallex, take the money, give the credit. When the
    # link closed meanwhile, reload says to open the page again: it no longer asks for the bank's approval, and says why.
    def pay
      purchase.finish(params[:intent_id])
      render json: { done: true }
    rescue Requests::Refused => e
      closed = e.code == Packages::Buy::LINK_CLOSED
      flash[:buy_error] = e.message if closed
      render json: { error: e.message, reload: closed }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    private

    def find_link
      @link = PackageLink.includes(:package_purchases, package: :sport, coach_profile: :user).find_by_code(params[:code])
      return if @link

      %w[setup paynow pay].include?(action_name) ? head(:not_found) : not_found
    end

    def purchase(service = Packages::Buy)
      service.new(@link, current_user, now: Time.current, auto_renew: auto_renew?, promo_code: text_param(:promo_code),
                                       shown_cents: params[:shown_cents], shown: text_param(:shown), shown_card: text_param(:shown_card), have_minutes: params[:have_minutes],
                                       latest_purchase: params[:latest_purchase])
    end

    # The block runs before a page whose price, or how long the credit lasts, changed opens again.
    def open_form(buy, sorry: "card_hold_unavailable")
      render json: buy.start
    rescue Requests::Refused => e
      changed = [ "package_price_changed", Shown::CODE ].include?(e.code)
      ask_next if (ask = e.code == Packages::Buy::HAVE_SOME)
      if changed
        flash[:buy_error] = e.message
        yield if block_given?
      end
      render json: { error: e.message, reload: changed || ask }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e, sorry)
    end

    # The page opens next at the bank's approval step, with the code and the "Renew automatically" box as sent.
    def approve_next
      flash[:package_approve] = "1"
      flash[:package_have] = text_param(:have_minutes)
      flash[:package_latest] = text_param(:latest_purchase)
      keep_choices
    end

    # The page opens next with its buy box asking "Buy another?", the same way.
    def ask_next
      flash[:package_another] = "1"
      keep_choices
    end

    def keep_choices
      flash[:package_auto_renew] = auto_renew? ? "1" : "0"
      flash[:package_promo_code] = text_param(:promo_code)
    end

    # "Renew automatically" is checked unless the student unchecked it.
    def auto_renew? = params[:auto_renew].to_s != "0"

    def page_path = "/p/#{@link.display_code}"

    # The coach's packages, when this one was picked there (BookingPagesController#package).
    def packages_path
      code, path = session[:packages_of]
      path if code == @link.code
    end

    # The page with this promo code read (none when nil) and "Renew automatically" kept as it was left, once it was sent.
    def page_with(promo, auto_renew: (auto_renew? if params.key?(:auto_renew)))
      kept = { promo_code: promo.to_s.strip.first(PromoCodes::MAX_TYPED).presence, auto_renew: { true => "1", false => "0" }[auto_renew] }.compact
      kept.empty? ? page_path : "#{page_path}?#{kept.to_query}"
    end

    def unavailable(error, sorry = "card_hold_unavailable")
      Rails.logger.warn("Package page: #{error.message}")
      render json: { error: Copy.refusal(sorry) }, status: :service_unavailable
    end
  end
end
