module Api
  module V1
    # The notification settings screen (spec, "Slice 8's choices", the settings screen; slice 8,
    # piece 10). A coach's two switches: the daily briefing (coach_profiles.daily_briefing, read by
    # Reminders::Briefing) and the notice of a new review (coach_profiles.review_notices, read by
    # Reviews::Write; slice 11, piece 4). Nothing else can be turned off: what waits on an answer, the
    # student's lesson reminder and the rain notice have no switch.
    class NotificationSettingsController < BaseController
      SWITCHES = %w[daily_briefing review_notices].freeze

      before_action :authenticate_user!

      # GET /api/v1/me/notifications
      def show
        render json: settings_json
      end

      # PATCH /api/v1/me/notifications {daily_briefing: true|false, review_notices: true|false}: either
      # or both. With neither, it is refused as a briefing switch that isn't true or false, as before
      # the second switch.
      def update
        return render_error(:forbidden, "forbidden", "Only a coach has these switches.") unless coach_profile

        sent = SWITCHES.select { params.key?(_1) }.presence || %w[daily_briefing]
        sent.each do |name|
          return render_error(:unprocessable_entity, "invalid_#{name}", "#{name} is true or false.") unless [ true, false ].include?(params[name])
        end

        coach_profile.update!(sent.index_with { params[_1] })
        render json: settings_json
      end

      private

      # A coach with a profile; a coach login still setting up has no switches yet.
      def coach_profile
        return @coach_profile if defined?(@coach_profile)

        @coach_profile = current_user.has_role?("coach") ? current_user.coach_profile : nil
      end

      def settings_json
        { coach: coach_profile.present?, daily_briefing: coach_profile&.daily_briefing, review_notices: coach_profile&.review_notices }
      end
    end
  end
end
