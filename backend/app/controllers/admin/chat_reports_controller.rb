module Admin
  # Marking a reported chat as dealt with (spec, Decided 9 Dec 2026): who and when are recorded, and
  # the report leaves the Reported list for "Dealt with".
  class ChatReportsController < BaseController
    # POST /chat_reports/:id/dealt_with
    def dealt_with
      report = ChatReport.find(params[:id])
      report.update!(dealt_with_at: Time.current, dealt_with_by: current_staff) unless report.dealt_with_at
      redirect_back_or_to admin_chats_path(view: "reported"), notice: "Marked as dealt with."
    end
  end
end
