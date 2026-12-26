module Web
  # "Approve your payment", hicoach.app/account/pay/LESSON (spec, "Approving a payment with the
  # bank", 9 Dec 2026): the student pays for a lesson while they are there, so their bank can approve
  # it with them. Airwallex's own form on the page does the paying and the bank's step; HiCoach's
  # server never receives a card number. Only whoever pays for the lesson, or may confirm its lesson
  # link, sees the page; for anyone else it isn't there. account/pay/class/PLACE is the same for a
  # student's place in a group class (Payments::ClassApproval), and account/pay/month/MONTH for a month
  # of a weekly class (Payments::MonthApproval).
  class PaymentsController < BaseController
    self.tab = :lessons
    # Each start opens a payment with Airwallex, so they are limited more tightly than pages.
    STARTS_A_MINUTE = 10

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }, only: :show
    rate_limit to: STARTS_A_MINUTE, within: 1.minute, by: -> { visitor }, name: "pay",
               with: -> { render json: { error: Copy.refusal("slow_down") }, status: :too_many_requests },
               only: %i[setup create]

    before_action -> { not_found unless Payments.on? }, only: :show
    before_action -> { head :not_found unless Payments.on? }, only: %i[setup create]
    before_action -> { ask_for_number(request.path) }, only: :show
    before_action -> { head :forbidden unless current_user }, only: %i[setup create]
    before_action :find_approval, if: :current_user
    # A booking the bank approves here has been sent already: its lesson's page still says so afterwards.
    # What was typed on a lesson link is still to be sent (LessonLinksController#keep_typed).
    before_action -> { %i[sent calendar_offer learner_name birth_year location_name location_detail].each { flash.keep(_1) } }

    # GET /account/pay/:lesson_id?return_to=/l/CODE
    def show
      @return_to = safe_return_path(params[:return_to]) || default_return if current_user
    end

    # POST /account/pay/:lesson_id/setup {shown_cents}: what Airwallex's form needs to start. When the amount is no
    # longer the one the page said, reload says to open the page again: it comes back with the new one and why.
    # saved: the bank had approved an earlier try already, so no form is needed and the page goes on as after one.
    def setup
      render json: @approval.start(shown_cents: params[:shown_cents])
    rescue Payments::Approval::Approved => e
      tell(e.payment)
      render json: { saved: true, next: next_page }.compact
    rescue Requests::Refused => e
      changed = e.code == "amount_changed"
      flash[:pay_error] = e.message if changed
      render json: { error: e.message, reload: changed }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    # POST /account/pay/:lesson_id {intent_id}: the form finished; check with Airwallex and record it.
    def create
      tell(@approval.finish(params[:intent_id]))
      render json: { done: true, next: next_page }.compact
    rescue Requests::Refused => e
      render json: { error: e.message }, status: :unprocessable_entity
    rescue Payments::Unavailable => e
      unavailable(e)
    end

    private

    # What the next page says: what was owed is paid ("Your card"), or the amount is held (Home, the lesson's page
    # or the next approval). A class's own page says itself what became of the place.
    def tell(payment)
      return if params[:month_id]

      paid = @approval.paid_cents(payment)
      if paid then flash[:card_paid] = ::Student::CardPage.paid_line(paid)
      else flash[:notice] = @approval.approved_line(payment)
      end
    end

    def find_approval
      if params[:place_id]
        place = GroupClassPlace.includes(:learner, group_class: [ :sport, { coach_profile: :user } ]).find_by(id: params[:place_id])
        @approval = Payments::ClassApproval.new(place, current_user, now: Time.current) if place
      elsif params[:month_id]
        month = ClassMonth.find_by(id: params[:month_id])
        @approval = Payments::MonthApproval.new(month, current_user, now: Time.current) if month
      else
        lesson = Lesson.includes(:sport, :learner, coach_profile: :user).find_by(id: params[:lesson_id])
        @approval = Payments::Approval.new(lesson, current_user, now: Time.current) if lesson
      end
      return if @approval&.allowed?

      return not_yours("payment") if action_name == "show"

      closed = @approval.link_closed_line if @approval && lesson?
      closed ? render(json: { error: closed }, status: :unprocessable_entity) : head(:not_found)
    end

    # Where the student goes afterwards when the page wasn't told: their card for an unpaid lesson,
    # otherwise the lesson's or the class's own page.
    def default_return
      return "/account/card" if @approval.reason == :unpaid

      params[:place_id] || params[:month_id] ? class_page : "/home/lessons/#{@approval.lesson.id}"
    end

    def class_page = "/g/#{@approval.occasion.shared_code}"

    def lesson? = !(params[:place_id] || params[:month_id])

    # A parent joining a class with two children approves a payment for each, as someone who asked for two lessons
    # together does: the next one's page.
    def next_page
      if lesson?
        lesson = @approval.next_lesson
        return (payment_page_path(lesson.id, return_to: "/home/lessons/#{lesson.id}") if lesson)
      end
      if params[:month_id]
        month = @approval.next_month
        return (month_payment_page_path(month.id, return_to: class_page) if month)
      end
      place = @approval.next_place if params[:place_id]
      class_payment_page_path(place.id, return_to: class_page) if place
    end

    def unavailable(error)
      Rails.logger.warn("Payment page: #{error.message}")
      render json: { error: Copy.refusal("card_hold_unavailable") }, status: :service_unavailable
    end
  end
end
