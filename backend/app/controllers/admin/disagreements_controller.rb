module Admin
  # The dispute log (spec, "Weather reports, coach no-show and contests", Joshua, 11 Dec 2026):
  # lessons a student or coach disagrees about, with what each side wrote. Any staff member sees the
  # page; staff named to approve payouts decide. The Disagreements link in the bar counts the open
  # ones. What students' banks take back is on Disputes.
  class DisagreementsController < BaseController
    DECIDED_SHOWN = 50

    # GET /disagreements
    def index
      all = Disagreement.includes(:opened_by, :replied_by, :decided_by, :files,
                                  lesson: [ :learner, :payer, :cancellation, :card_payments, { coach_profile: :user } ])
      @open = all.undecided.order(:opened_at)
      @decided = all.where.not(decided_at: nil).order(decided_at: :desc).limit(DECIDED_SHOWN)
      @approver = StaffMember.approves_payouts?(current_staff)
      @earned = CoachEarning.where(lesson_id: @open.map(&:lesson_id), card_dispute_id: nil).group(:lesson_id).sum(:amount_cents)
      lessons = @open.map(&:lesson)
      @chats = Conversation.where(coach_profile_id: lessons.map(&:coach_profile_id), person_id: lessons.map(&:payer_id))
                           .index_by { [ _1.coach_profile_id, _1.person_id ] }
    end

    # GET /disagreements/files/:file_id: opens a photo or PDF either side sent.
    def file
      file = DisagreementFile.where.not(disagreement_id: nil).find(params[:file_id])
      redirect_to Disagreements::Files.link!(file), allow_other_host: true
    rescue Requests::Refused, MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      redirect_to admin_disagreements_path, alert: "That file can't be opened right now. Try again soon."
    end

    # POST /disagreements/:id/decide {decision}
    def decide
      disagreement = Disagreement.find(params[:id])
      Disagreements::Decide.new(disagreement, decision: params[:decision], by: current_staff, now: Time.current).call
      redirect_to admin_disagreements_path, notice: "Decided: the lesson stays as it is. Both sides are told."
    rescue Refused => e
      redirect_to admin_disagreements_path, alert: e.message
    end
  end
end
