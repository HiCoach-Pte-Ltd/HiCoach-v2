module Api
  module V1
    # Apple Calendar on the iPhone (PhoneCalendars): turning it on for this sign-in's phone, the times
    # the phone says its person is busy, what its HiCoach calendar holds, and turning it off. For any
    # signed-in login, coach or student, as /api/v1/devices is. Nothing here needs Google's keys.
    class CalendarPhonesController < BaseController
      before_action :authenticate_user!

      # PUT /api/v1/calendar/phone {phone_id, replace}
      def update
        sign_in = current_sign_in
        return signed_out unless sign_in

        notice = nil
        connection = PhoneCalendars.turn_on(sign_in, phone_id: params[:phone_id], replace: params[:replace]) do |lessons|
          notice ||= PhoneCalendars::GOOGLE_LEFT[lessons]
        end
        render json: answer(connection).merge(notice: notice)
      rescue ::Requests::Refused => e
        render_error e.http_status, e.code, e.message
      rescue ActiveRecord::RecordInvalid, ActiveRecord::InvalidForeignKey
        # The sign-in ended while this request was on its way: the input is checked first, so the
        # sign-in it belongs to is all that can be missing.
        signed_out
      end

      # PUT /api/v1/calendar/phone/busy {phone_id, spans: [{starts_at, ends_at}]}
      def busy
        sign_in = current_sign_in
        return signed_out unless sign_in

        connection = PhoneCalendars.busy(sign_in, phone_id: params[:phone_id], spans: params.to_unsafe_h["spans"])
        return render_error(:not_found, "not_found", "Apple Calendar isn't on for this iPhone.") unless connection

        render json: answer(connection)
      rescue ::Requests::Refused => e
        render_error e.http_status, e.code, e.message
      end

      # POST /api/v1/calendar/phone/sync {phone_id, calendar_found, events: [{key, title, location, notes, starts_at, ends_at}]}
      def sync
        sign_in = current_sign_in
        return signed_out unless sign_in

        answer = PhoneCalendars.sync(sign_in, phone_id: params[:phone_id], calendar_found: params[:calendar_found],
                                              events: params.to_unsafe_h["events"])
        return render_error(:not_found, "not_found", "Apple Calendar isn't on for this iPhone.") unless answer

        render json: answer
      rescue ::Requests::Refused => e
        render_error e.http_status, e.code, e.message
      end

      # DELETE /api/v1/calendar/phone
      def destroy
        return render_error(:not_found, "not_found", "Apple Calendar isn't on.") unless PhoneCalendars.turn_off(current_user)

        head :no_content
      end

      private

      def answer(connection) = { phone_calendar: { busy_read_at: connection.busy_read_at&.iso8601 } }

      def signed_out = render_error(:unauthorized, "unauthorized", "Sign in to continue.")
    end
  end
end
