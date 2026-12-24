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
                   with: -> { render_error(:too_many_requests, "slow_down", Copy.refusal("slow_down")) }, store: Rails.cache,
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

        # POST .../setup {shown_cents}: what Airwallex's screen needs to start. An earlier try for the same lesson is let go
        # first, so the price is never asked for twice. shown_cents is the screen's, sent back as it came: when the
        # amount is no longer that, nothing is started (amount_changed) and the app reads the screen again.
        def setup
          render json: { session: ::Payments::AppSession.payment(@approval.start(shown_cents: params[:shown_cents]), amount_cents: @approval.amount_cents) }
        end

        # POST ... {intent_id}: Airwallex's screen finished; check with Airwallex and record it. notice: what was held
        # or paid. next: the approval screen of another of their lessons the bank wants to approve, or of another place
        # this login is joining the class with, which hicoach.app's page goes on to as well.
        def create
          payment = @approval.finish(params[:intent_id])
          paid = @approval.paid_cents(payment)
          following = params[:kind] == "class_places" ? @approval.next_place : @approval.next_lesson
          render json: { done: true, notice: paid ? ::Student::CardPage.paid_line(paid) : @approval.approved_line(payment),
                         next: following && { api_path: ::Student::App::PaymentScreen.path(following) } }.compact
        end

        private

        def find_approval
          @approval = ::Student::App::PaymentScreen.find(params[:kind], params[:id], current_user, now: Time.current) if ::Payments.on?
          return if @approval

          closed = link_closed_line if ::Payments.on? && action_name != "show"
          closed ? render_error(:conflict, "link_closed", closed) : not_found("payment_not_yours")
        end

        # They were paying to accept a lesson link that closed meanwhile (Payments::Approval#link_closed_line).
        def link_closed_line
          lesson = Lesson.find_by(id: params[:id].to_s) if params[:kind] == "lessons"
          ::Payments::Approval.new(lesson, current_user, now: Time.current).link_closed_line if lesson
        end
      end
    end
  end
end
