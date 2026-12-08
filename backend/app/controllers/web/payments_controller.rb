module Web
  # "Approve your payment", hicoach.app/account/pay/LESSON (spec, "Approving a payment with the
  # bank", 9 Dec 2026): the student pays for a lesson while they are there, so their bank can approve
  # it with them. Airwallex's own form on the page does the paying and the bank's step; HiCoach's
  # server never receives a card number. Only whoever pays for the lesson, or may confirm its lesson
  # link, sees the page; for anyone else it isn't there.
  class PaymentsController < BaseController
    # Each start opens a payment with Airwallex, so they are limited more tightly than pages.
    STARTS_A_MINUTE = 10

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }, only: :show
    rate_limit to: STARTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, name: "pay",
               with: -> { render json: { error: Copy.refusal("card_unavailable") }, status: :too_many_requests },
               only: %i[setup create]

    before_action -> { not_found unless Payments.on? }, only: :show
    before_action -> { head :not_found unless Payments.on? }, only: %i[setup create]
    before_action -> { ask_for_number(request.path) }, only: :show
    before_action -> { head :forbidden unless current_user }, only: %i[setup create]
    before_action :find_approval, if: :current_user

    # GET /account/pay/:lesson_id?return_to=/l/CODE
    def show
      @return_to = safe_return_path(params[:return_to]) || default_return if current_user
    end

    # POST /account/pay/:lesson_id/setup: what Airwallex's form needs to start.
    def setup
      render json: @approval.start
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /account/pay/:lesson_id {intent_id}: the form finished; check with Airwallex and record it.
    def create
      @approval.finish(params[:intent_id])
      render json: { done: true }
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    private

    def find_approval
      lesson = Lesson.includes(:sport, :learner, coach_profile: :user).find_by(id: params[:lesson_id])
      @approval = Payments::Approval.new(lesson, current_user, now: Time.current) if lesson
      return if @approval&.allowed?

      action_name == "show" ? not_found : head(:not_found)
    end

    # Where the student goes afterwards when the page wasn't told: their card for an unpaid lesson,
    # otherwise the lesson's own page.
    def default_return
      @approval.reason == :unpaid ? "/account/card" : "/home/lessons/#{@approval.lesson.id}"
    end

    def unavailable(error)
      Rails.logger.warn("Payment page: #{error.message}")
      render json: { error: Copy.refusal("card_hold_unavailable") }, status: :service_unavailable
    end
  end
end
