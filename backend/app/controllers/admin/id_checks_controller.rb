module Admin
  # The pictures of a coach's ID, and staff's two buttons (Admin::IdCheck).
  class IdChecksController < BaseController
    # GET /coaches/:coach_id/id_check: who opened it and when is kept (StaffAction).
    def show
      @pictures = coach.id_pictures.waiting.order(side: :desc).to_a
      if @pictures.empty?
        # A button pressed too late lands here first, with why (IdCheck#still_these!).
        return redirect_to(admin_coach_path(coach, anchor: "badge"), alert: flash[:alert] || "No picture of an ID waits here.")
      end

      keep_action("Opened the pictures of the ID", coach: coach)
    end

    # GET /coaches/:coach_id/id_check/pictures/:picture_id: the picture itself, sent by this server, so that every view needs a
    # signed-in staff member and no link to the file exists. BaseController says "no-store".
    def picture
      picture = IdPicture.waiting.find_by!(id: params[:picture_id], coach_profile_id: params[:coach_id])
      data = MediaStore.for_ids&.start(picture.key, IdPicture::MAX_BYTES) or return head(:not_found)
      send_data data, type: picture.content_type, disposition: "inline", filename: "id.#{IdPicture::TYPES.fetch(picture.content_type)}"
    rescue MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      head :service_unavailable
    end

    # POST /coaches/:coach_id/id_check {card, seen}: card is one of IdCheck::CARDS.
    def create
      act { check.fine!(card: params[:card], seen: params[:seen]) }
    end

    # DELETE /coaches/:coach_id/id_check {seen, note}: note is what the coach reads.
    def destroy
      act { check.ask_again!(text_param(:note), seen: params[:seen]) }
    end

    private

    def check = IdCheck.new(coach, by: current_staff)
    def coach = @coach ||= CoachProfile.includes(:user).find(params[:coach_id])

    def act
      redirect_to admin_coach_path(coach, anchor: "badge"), notice: yield
    rescue Refused => e
      redirect_to admin_coach_id_check_path(coach), **refusal(e)
    end
  end
end
