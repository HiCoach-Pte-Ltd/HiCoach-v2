module Api
  module V1
    module Coach
      # The rain notices the app shows over any screen (spec, "Rain notice"). They are listed with the
      # requests (RequestsController).
      class RainNoticesController < CoachController
        # POST /api/v1/coach/rain_notices/:id/read
        # Closes it, on every device.
        def read
          notice = current_user.notifications.find_by(id: params[:id], kind: ::Rain::Notices::KIND)
          return render_error(:not_found, "not_found", "That notice isn't there any more.") unless notice

          notice.update!(read_at: Time.current) unless notice.read_at
          head :no_content
        end
      end
    end
  end
end
