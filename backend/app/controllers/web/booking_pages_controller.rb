module Web
  # A coach's booking page address, hicoach.app/daniel-reyes. Until students can pick a time there
  # (slice 7) it shows a simple page: the coach's name and photo, and "Ask Daniel for a lesson link"
  # (answers of 7 Dec 2026). An address the coach used before forwards to the current one.
  class BookingPagesController < BaseController
    # GET /:slug
    def show
      @coach = CoachProfile.find_by(slug: params[:slug])
      return if @coach

      old = CoachProfileOldSlug.find_by(slug: params[:slug])
      return redirect_to("/#{old.coach_profile.slug}", status: :moved_permanently) if old

      not_found
    end
  end
end
