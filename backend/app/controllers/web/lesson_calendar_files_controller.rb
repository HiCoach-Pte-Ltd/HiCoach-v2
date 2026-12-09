module Web
  # The calendar file behind "Add to calendar" on a lesson (LessonCalendarFile). A link that is
  # wrong or more than a day old, or a lesson that is no longer confirmed, is not found.
  class LessonCalendarFilesController < BaseController
    def show
      lesson = LessonCalendarFile.lesson_for(params[:t])
      return head :not_found unless lesson&.status == "confirmed"

      send_data LessonCalendarFile.text(lesson, now: Time.current), type: "text/calendar; charset=utf-8",
                                                                    disposition: "inline", filename: "hicoach-lesson.ics"
    end
  end
end
