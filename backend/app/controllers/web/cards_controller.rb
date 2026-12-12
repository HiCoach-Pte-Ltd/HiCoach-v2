module Web
  # "Your card", hicoach.app/account/card (spec, "HiCoach as the coaches' business tool, 8 Dec 2026"):
  # the card a student or parent pays lessons with. The card number is typed into Airwallex's form on
  # the page and goes straight to Airwallex; HiCoach's server never receives it. Saving a card takes
  # nothing from it. The page isn't there while payments are off (no Airwallex keys).
  #
  # A lesson that is still unpaid is paid here (spec, "A lesson that is still unpaid"): by Pay now
  # with the saved card, or by adding another card, which pays it at once.
  class CardsController < BaseController
    self.tab = :account
    # Each card set-up opens a payment with Airwallex, so they are limited more tightly than pages.
    SETUPS_A_MINUTE = 10

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: :show
    rate_limit to: SETUPS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, name: "card",
               with: -> { render json: { error: Copy.refusal("card_unavailable") }, status: :too_many_requests },
               only: %i[setup create pay]

    before_action -> { not_found unless Payments.on? }, only: :show
    before_action -> { head :not_found unless Payments.on? }, only: %i[setup create pay]
    before_action -> { ask_for_number("/account/card") }, only: :show
    before_action -> { head :forbidden unless current_user }, only: %i[setup create pay]

    # GET /account/card?return_to=/l/CODE
    def show
      @return_to = safe_return_path(params[:return_to])
      @card = current_user&.payment_cards&.active&.first
      @expired = @card&.expired?(Time.current.in_time_zone("Asia/Singapore").to_date)
      @owed = current_user ? UnpaidCharge.owing.where(payer: current_user).includes(:lesson, group_class_place: :group_class).order(:created_at).to_a : []
      @page = Student::CardPage.new(@owed)
    end

    # POST /account/card/setup: what Airwallex's card form needs to start.
    def setup
      render json: Payments::StartCard.new(current_user).call
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /account/card {intent_id}: the card form finished; check with Airwallex and keep the card.
    def create
      card = Payments::SaveCard.new(current_user, intent_id: params[:intent_id], now: Time.current).call
      pay_what_is_owed
      render json: { card: card.label }
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /account/card/pay {return_to}: tries the lessons that aren't paid yet on the saved card.
    def pay
      back = card_page_path(return_to: safe_return_path(params[:return_to]))
      charges = Payments::Unpaid.pay(current_user, now: Time.current)
      # The bank wants to approve the payment with the student: that happens on its own page.
      waiting = charges.reject(&:paid?).find { _1.subject.card_payments.exists?(status: "needs_action") }
      return redirect_to(approval_path(waiting.subject, return_to: "/account/card")) if waiting

      if charges.all?(&:paid?)
        flash[:card_paid] = "Paid. Thank you." if charges.any?
      else
        flash[:card_error] = Copy.refusal("payment_not_taken")
      end
      redirect_to back
    rescue Payments::Unavailable => e
      Rails.logger.warn("Card page: #{e.message}")
      flash[:card_error] = Copy.refusal("card_hold_unavailable")
      redirect_to back
    end

    private

    # A new card pays what is still owed at once. If Airwallex can't be reached just now the card
    # is still saved, and the page goes on saying what is owed.
    def pay_what_is_owed
      Payments::Unpaid.pay(current_user, now: Time.current)
    rescue Payments::Unavailable => e
      Rails.logger.warn("Card page: #{e.message}")
    end

    def unavailable(error)
      Rails.logger.warn("Card page: #{error.message}")
      render json: { error: Copy.refusal("card_unavailable") }, status: :service_unavailable
    end
  end
end
