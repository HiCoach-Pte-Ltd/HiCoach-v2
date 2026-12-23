module Web
  # The calendar file behind "Add to calendar" on a lesson or a group class (LessonCalendarFile). A
  # link that is wrong or more than an hour old, or a lesson or class that is no longer on, is not found.
  class LessonCalendarFilesController < BaseController
    def show
      record = LessonCalendarFile.find(params[:kind], params[:t])
      return head :not_found unless record

      send_data LessonCalendarFile.text(record, now: Time.current), type: "text/calendar; charset=utf-8",
                                                                    disposition: "inline", filename: "hicoach-#{params[:kind]}.ics"
    end
  end
end
