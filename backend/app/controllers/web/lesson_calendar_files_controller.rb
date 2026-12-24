module Web
  # The calendar file behind "Add to calendar" on a lesson or a group class (LessonCalendarFile). A
  # link that is wrong or more than an hour old, or a lesson or class that is no longer on, is not found.
  class LessonCalendarFilesController < BaseController
    def show
      record = LessonCalendarFile.find(params[:kind], params[:t])
      return gone unless record

      send_data LessonCalendarFile.text(record, now: Time.current), type: "text/calendar; charset=utf-8",
                                                                    disposition: "inline", filename: "hicoach-#{params[:kind]}.ics"
    end

    private

    # The link lasts an hour (LessonCalendarFile::LIFE), so a page opened later, or a wrong link, or a
    # lesson or class no longer on, now meets words rather than a blank 404: it is made when the screen
    # loads and isn't remade when the app comes back to the front, so with an hour this is common. The
    # words also reach app builds already out (question P47, waits for Joshua).
    def gone
      thing = params[:kind] == "class" ? "class" : "lesson"
      not_found(title: "This link has ended",
                line: "Open the #{thing} in HiCoach again, then tap Add to calendar.",
                way_on: [ WebAddress.url(""), "Go to HiCoach" ])
    end
  end
end
