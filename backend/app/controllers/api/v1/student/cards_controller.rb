module Api
  module V1
    module Student
      # "Your card" in the app (piece A5; spec, "Saving a card" and "A lesson that is still unpaid"): the
      # services and sentences of hicoach.app/account/card (Web::CardsController, Student::CardPage). The card
      # number is typed into Airwallex's own screen in the app and goes straight to Airwallex; this server
      # never receives it. A card, and what is owed, are the signed-in login's own: there is no id to ask for
      # anyone else's. While payments are off the screen says so, and nothing can be started.
      class CardsController < StudentController
        # Each of these asks Airwallex, so they are limited as the website limits them, for each login.
        rate_limit to: ::Web::CardsController::SETUPS_A_MINUTE, within: 1.minute, by: -> { current_user.id }, name: "card",
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache,
                   only: %i[setup create pay]

        before_action -> { render_error(:conflict, "cards_off", Copy.refusal("cards_off")) unless Payments.on? }, only: %i[setup create pay]
        rescue_from(::Requests::Refused) { |e| render_error e.http_status, e.code, e.message }

        # GET /api/v1/student/card
        def show
          ::Student::CardPage.find_lost_on_opening(current_user, now: Time.current)
          render json: screen
        end

        # POST /api/v1/student/card/setup: what Airwallex's card screen needs to start. Nothing is taken. When a card
        # added before was found there is no session: screen is the screen with it.
        def setup
          return render(json: { session: nil, screen: screen }) if ::Student::CardPage.find_lost(current_user, now: Time.current)

          render json: { session: ::Payments::AppSession.save_card(current_user) }
        rescue ::Payments::Unavailable => e
          unavailable(e, "card_unavailable")
        end

        # POST /api/v1/student/card {intent_id, shown_cents}: Airwallex's screen finished; check with Airwallex, keep
        # the card, and pay what is owed with it. shown_cents is the screen's, sent back as it came: when what is owed
        # is no longer that, the card is kept but pays nothing (amount_changed) and the app reads the screen again.
        # The screen, with what was paid with the card (CardPage.paid_line) as notice, or why it paid nothing as not_paid.
        def create
          paid = ::Student::CardPage.save(current_user, intent_id: params[:intent_id], now: Time.current, shown_cents: params[:shown_cents]).paid
          return render_error(:conflict, paid.refusal, Copy.refusal(paid.refusal)) if paid.refusal == "amount_changed"

          render json: { **screen, notice: paid.notice, not_paid: (Copy.refusal(paid.refusal) if paid.refusal) }
        rescue ::Payments::Unavailable => e
          unavailable(e, "card_unavailable")
        end

        # POST /api/v1/student/card/pay {shown_cents}: tries what isn't paid yet on the saved card.
        def pay
          paid = ::Student::CardPage.pay(current_user, now: Time.current, shown_cents: params[:shown_cents])
          return render_error(:conflict, paid.refusal, Copy.refusal(paid.refusal)) if paid.refusal

          render json: ::Student::App::CardScreen.paid(paid, current_user, now: Time.current)
        rescue ::Payments::Unavailable => e
          unavailable(e, "card_hold_unavailable")
        end

        private

        def screen = ::Student::App::CardScreen.new(current_user, now: Time.current).call

        def unavailable(error, code)
          Rails.logger.warn("Card screen: #{error.message}")
          render_error(:service_unavailable, code, Copy.refusal(code))
        end
      end
    end
  end
end
