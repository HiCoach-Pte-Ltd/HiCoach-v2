module Api
  module V1
    # The notification settings screen (spec, "Slice 8's choices", the settings screen; slice 8,
    # piece 10). The only switch is the coach's daily briefing (coach_profiles.daily_briefing, read by
    # Reminders::Briefing). Nothing else can be turned off: what waits on an answer, the student's
    # lesson reminder and the rain notice have no switch.
    class NotificationSettingsController < BaseController
      before_action :authenticate_user!

      # GET /api/v1/me/notifications
      def show
        render json: settings_json
      end

      # PATCH /api/v1/me/notifications {daily_briefing: true|false}
      def update
        return render_error(:forbidden, "forbidden", "Only a coach has a daily briefing.") unless coach_profile

        on = params[:daily_briefing]
        return render_error(:unprocessable_entity, "invalid_daily_briefing", "daily_briefing is true or false.") unless [ true, false ].include?(on)

        coach_profile.update!(daily_briefing: on)
        render json: settings_json
      end

      private

      # A coach with a profile; a coach login still setting up has no briefing yet.
      def coach_profile
        return @coach_profile if defined?(@coach_profile)

        @coach_profile = current_user.has_role?("coach") ? current_user.coach_profile : nil
      end

      def settings_json
        { coach: coach_profile.present?, daily_briefing: coach_profile&.daily_briefing }
      end
    end
  end
end
