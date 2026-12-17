module Api
  module V1
    module Student
      # "Approve your payment" in the app (piece A5; spec, "Approving a payment with the bank"): the services
      # and sentences of hicoach.app/account/pay/<lesson> and /account/pay/class/<place> (Web::PaymentsController,
      # Payments::Approval, Payments::ClassApproval). Airwallex's own screen in the app does the paying and the
      # bank's step; this server never receives a card number, and believes the approval only after asking
      # Airwallex itself. Only whoever pays for the lesson or place, or may accept the lesson's link, has
      # one: for anyone else, and while payments are off, it isn't there.
      class PaymentsController < StudentController
        # Airwallex couldn't be asked just now, or another try for the same lesson started a moment ago.
        UNAVAILABLE = "card_hold_unavailable".freeze

        # Each start opens a payment with Airwallex, so they are limited as the website limits them, for each login.
        rate_limit to: ::Web::PaymentsController::STARTS_A_MINUTE, within: 1.minute, by: -> { current_user.id }, name: "pay",
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("card_unavailable")) }, store: Rails.cache,
                   only: %i[setup create]

        before_action :find_approval
        rescue_from(::Requests::Refused) { |e| render_error(e.code == UNAVAILABLE ? :service_unavailable : e.http_status, e.code, e.message) }
        rescue_from ::Payments::Unavailable do |e|
          Rails.logger.warn("Payment screen: #{e.message}")
          render_error(:service_unavailable, UNAVAILABLE, Copy.refusal(UNAVAILABLE))
        end

        # GET /api/v1/student/payments/lessons/:id, GET /api/v1/student/payments/class_places/:id
        def show
          render json: ::Student::App::PaymentScreen.new(@approval).call
        end

        # POST .../setup: what Airwallex's screen needs to start. An earlier try for the same lesson is let go
        # first, so the price is never asked for twice.
        def setup
          render json: { session: ::Payments::AppSession.payment(@approval.start, amount_cents: @approval.amount_cents) }
        end

        # POST ... {intent_id}: Airwallex's screen finished; check with Airwallex and record it. next: the approval
        # screen of another place this login is joining the class with, which hicoach.app's page goes on to as well.
        def create
          @approval.finish(params[:intent_id])
          place = @approval.next_place if params[:kind] == "class_places"
          render json: { done: true, next: place && { api_path: ::Student::App::PaymentScreen.path(place) } }.compact
        end

        private

        def find_approval
          @approval = ::Student::App::PaymentScreen.find(params[:kind], params[:id], current_user, now: Time.current) if ::Payments.on?
          not_found unless @approval
        end
      end
    end
  end
end
