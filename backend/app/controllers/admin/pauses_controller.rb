module Admin
  # "Close HiCoach": closing it for a short while, opening it again, and each time it was closed (Admin::Pauses).
  # Everyone on staff reads the page.
  class PausesController < BaseController
    helper_method :what

    # GET /pauses
    def index
      @pause = Paused.standing
      @past = Pause.where.not(ended_at: nil).includes(:started_by, :ended_by).order(started_at: :desc).limit(50)
      @approver = StaffMember.approves_payouts?(current_staff)
      @waiting = Pauses::Waiting.new(now: Time.current).line if @approver
      # What was typed before a refusal, or how it is closed now.
      typed = params.key?(:reason)
      @boxes = { reason: typed ? text_param(:reason) : @pause&.reason,
                 let_in: typed ? text_param(:let_in) : @pause&.let_in_emails&.join("\n"),
                 sign_in_shut: typed ? params[:sign_in_shut] == "1" : @pause&.sign_in_shut,
                 cards_stopped: typed ? params[:cards_stopped] == "1" : @pause&.cards_stopped }
    end

    # POST /pauses {reason, sign_in_shut, cards_stopped, let_in, seen}
    def create
      Pauses.close!(staff: current_staff, reason: text_param(:reason), sign_in_shut: params[:sign_in_shut] == "1",
                    cards_stopped: params[:cards_stopped] == "1", let_in: text_param(:let_in), now: Time.current, seen: text_param(:seen))
      redirect_to admin_pauses_path, notice: "HiCoach is closed. Open it again on this page."
    rescue Pauses::Unseen => e
      redirect_to admin_pauses_path, alert: e.message
    rescue Refused => e
      show_again(e.message)
    end

    # DELETE /pauses/standing {seen}
    def destroy
      Pauses.open!(staff: current_staff, now: Time.current, seen: text_param(:seen))
      redirect_to admin_pauses_path, notice: "HiCoach is open."
    rescue Refused => e
      redirect_to admin_pauses_path, alert: e.message
    end

    private

    # What is shut: "Anything new, signing in, card holds and charges"
    def what(pause) = Pauses.what(pause)
  end
end
