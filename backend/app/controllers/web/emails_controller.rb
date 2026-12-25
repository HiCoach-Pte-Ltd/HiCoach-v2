module Web
  # The page behind "I no longer want to receive reminders" at the foot of a reminder email,
  # hicoach.app/emails/stop/CODE (spec, "Notifications", 9 Dec 2026). The code is signed for one
  # person at one email address (Emails.stop_url), so the page needs no sign-in. Opening it changes nothing: the button
  # on it does, so a mail app that opens links to check them stops nobody's reminders.
  class EmailsController < BaseController
    # A code that isn't whole, or was sent to an address the account has no more. Recommended: Claude's choice, 25 Dec 2026.
    NEWEST = "To stop reminder emails or turn them back on, open the link at the foot of the newest one. Or write to #{::Emails::HELP}.".freeze

    skip_before_action :ask_parent_first
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    # A mail app's own "unsubscribe" button posts here with no page and no cookie; the signed code
    # is what lets it through.
    skip_forgery_protection only: :stop
    before_action :find_user

    # GET /emails/stop/:token
    def show; end

    # POST /emails/stop/:token
    def stop
      @user.update!(reminder_emails_stopped_at: Time.current) unless @user.reminder_emails_stopped_at
      redirect_to stop_emails_page_path(params[:token]), status: :see_other
    end

    # POST /emails/stop/:token/undo
    def start
      @user.update!(reminder_emails_stopped_at: nil)
      redirect_to stop_emails_page_path(params[:token]), status: :see_other
    end

    private

    def find_user
      @user = ::Emails.user_for(params[:token])
      return not_found(title: "This link doesn't work", line: NEWEST) unless @user

      # Opened from an email somebody passed on. Never whose: the page is for anyone with the link.
      @someone_elses = current_user && current_user.id != @user.id
    end
  end
end
