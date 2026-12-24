module Admin
  # HiCoach removing a coach's photo or showcase video (spec, "Coach set-up, 7 Dec 2026": they show at
  # once, with no review first; HiCoach can remove either from the admin panel).
  class CoachMediaController < BaseController
    # DELETE /coaches/:coach_id/media/:kind (photo or video) {seen}: the file the page showed
    def destroy
      coach = CoachProfile.includes(:user).find(params[:coach_id])
      kind = params[:kind] == "video" ? "video" : "photo"
      there = coach["#{kind}_key"].present?
      ::Coach::Media.new(coach).remove!(kind, seen: params[:seen])
      keep_action("Removed the #{kind == 'video' ? 'showcase video' : 'photo'}", coach: coach) if there
      redirect_to admin_coach_path(coach, anchor: "media"), notice: "#{coach.user.name}'s #{kind} is removed."
    rescue ::Requests::Refused => e
      redirect_to admin_coach_path(coach, anchor: "media"), **refusal(e)
    end
  end
end
