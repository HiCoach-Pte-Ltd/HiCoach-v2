module Admin
  # Marking a reported chat as dealt with (spec, Decided 9 Dec 2026): who and when are recorded, and
  # the report leaves the Reported list for "Dealt with". A second staff member who presses it changes nothing.
  class ChatReportsController < BaseController
    # POST /chat_reports/:id/dealt_with
    def dealt_with
      report = ChatReport.find(params[:id])
      marked = report.deal_with!(current_staff, now: Time.current)
      redirect_back_or_to admin_chats_path(view: "reported"), notice: marked ? "Marked as dealt with." : "Already dealt with."
    end
  end
end
