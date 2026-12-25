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

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }, only: :show
    rate_limit to: SETUPS_A_MINUTE, within: 1.minute, by: -> { visitor }, name: "card",
               with: -> { render json: { error: Copy.refusal("slow_down") }, status: :too_many_requests },
               only: %i[setup create pay]

    before_action -> { not_found unless Payments.on? }, only: :show
    before_action -> { head :not_found unless Payments.on? }, only: %i[setup create pay]
    before_action -> { ask_for_number("/account/card") }, only: :show
    before_action -> { head :forbidden unless current_user }, only: %i[setup create pay]
    # What was picked on a booking page, or who on a class's, whose card was declined is there again after the card is changed.
    before_action -> { [ :book_kept, :who_sent ].each { flash.keep(_1) } }, only: %i[show create pay]

    # GET /account/card?return_to=/l/CODE
    def show
      @return_to = safe_return_path(params[:return_to])
      return unless current_user

      Student::CardPage.find_lost_on_opening(current_user, now: Time.current)
      @page = Student::CardPage.new(current_user, now: Time.current)
      # They pressed "Add a card to accept", "to join" or "to buy" already. Not over something to pay, or a message about the card they have.
      @opens_form = @return_to.to_s.start_with?("/l/", "/g/", "/p/") && !@page.usable? && @page.owed.none? && flash[:card_error].blank?
    end

    # POST /account/card/setup: what Airwallex's card form needs to start; or saved, when a card added before was
    # found and no form is needed. next: this page, when something is owed that the card can now pay.
    def setup
      if Student::CardPage.find_lost(current_user, now: Time.current)
        flash[:card_paid] = Student::CardPage::SAVED
        return render json: { saved: true, next: (card_page_path if UnpaidCharge.owing_by?(current_user)) }
      end

      render json: Payments::StartCard.new(current_user).call
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /account/card {intent_id, return_to, shown_cents}: the card form finished; check with Airwallex and keep the card.
    # next: where the page goes. When something was owed that is this page again, which says what became of it.
    def create
      saved = Student::CardPage.save(current_user, intent_id: params[:intent_id], now: Time.current, shown_cents: params[:shown_cents])
      if saved.paid == Student::CardPage::NOTHING_OWED
        flash[:card_paid] = Student::CardPage::SAVED
        back = safe_return_path(params[:return_to]) || card_page_path
      else
        back = after_paying(saved.paid)
      end
      render json: { card: saved.card.label, next: back }
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /account/card/pay {return_to, shown_cents}: tries the lessons that aren't paid yet on the saved card.
    # shown_cents, here and in create, is what the page said is owed: when it changed, nothing is taken.
    def pay
      redirect_to after_paying(Student::CardPage.pay(current_user, now: Time.current, shown_cents: params[:shown_cents]))
    rescue Payments::Unavailable => e
      Rails.logger.warn("Card page: #{e.message}")
      flash[:card_error] = Copy.refusal("card_hold_unavailable")
      redirect_to this_page
    end

    private

    def this_page = card_page_path({ return_to: safe_return_path(params[:return_to]) }.compact)

    # The page after what was owed was tried (Student::CardPage::Paid), and what it says.
    def after_paying(paid)
      # The bank wants to approve the payment with the student: that happens on its own page.
      return approval_path(paid.approve, return_to: this_page) if paid.approve

      flash[:card_paid] = paid.notice if paid.notice
      flash[:card_error] = Copy.refusal(paid.refusal) if paid.refusal
      this_page
    end

    def unavailable(error)
      Rails.logger.warn("Card page: #{error.message}")
      render json: { error: Copy.refusal("card_unavailable") }, status: :service_unavailable
    end
  end
end
