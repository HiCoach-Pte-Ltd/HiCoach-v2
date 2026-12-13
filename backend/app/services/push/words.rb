module Push
  # What each kind of notice says on the phone, the app address it opens, and whether it is an alarm
  # (spec, "Slice 8's choices": the words of a push are the app's or hicoach.app's words for that change,
  # written on the server). The app shows them as they come and works out no words of its own.
  #
  # The address is one of two shapes:
  #   "/schedule?show=requests", "/my/lessons/<id>"   a screen of the app's router
  #                    (mobile/lib/app/router.dart); "/my/..." is the student side
  #   "https://hicoach.app/account/card"   a page of the student's website, the one the urgent email
  #                    opens (WebAddress: the test site's own address until cutover). The app opens it
  #                    through mobile/lib/app/web_links.dart, or hands it to the browser.
  #
  # Piece 3 has words for what waits on an answer, the urgent kinds (Emails::Urgent) and the rain
  # notice. Every other kind gets its words in piece 5 and isn't pushed until then.
  # lesson_cancelled_account_off is never pushed: the spec keeps it to the app ("Accounts that are
  # switched off").
  #
  # Alarm: a coach's request or report (the briefing joins them in piece 7). Everything else, and
  # anything a student is sent, is an ordinary notice.
  #
  # Channel: the Android notice channel the push shows in (the app makes the four at start,
  # mobile/lib/core/push/push_phone.dart), so a person can quiet one kind on the phone; the app also
  # reads it to know what to load again when a push comes in while it is open:
  #   "requests"   Requests and alarms: the coach's alarms, and whatever waits on this person's answer
  #                (a disagreement, the coach's request to move a lesson, a student's urgent kinds)
  #   "reminders"  Reminders: the reminder schedule, the lesson reminder, the briefing (pieces 6 and 7)
  #   "messages"   Messages: chat messages (piece 5)
  #   "other"      Other: everything else (the rain notice, a coach told of a lost payment)
  class Words
    NEVER = %w[lesson_cancelled_account_off].freeze
    COACH_ALARMS = %w[booking_requested series_requested reschedule_requested student_weather_reported no_show_reported
                      lesson_hold_lost].freeze
    URGENT = (Emails::Urgent::KINDS + Emails::UrgentClass::KINDS + Emails::Urgent::PACKAGE_KINDS).freeze
    # Not alarms, but each asks this person for an answer.
    ANSWER = %w[lesson_disagreed reschedule_proposed].freeze
    KINDS = (COACH_ALARMS + ANSWER + %w[rain_before_lesson] + URGENT).uniq.freeze
    CHANNELS = %w[requests reminders messages other].freeze

    REQUESTS = "/schedule?show=requests".freeze

    def self.pushed?(kind) = KINDS.include?(kind)

    # The Message for this notice, or nil when it isn't pushed, or what it is about is gone.
    def self.for(notification)
      return unless pushed?(notification.kind)

      new(notification).message
    end

    def initialize(notification)
      @notification = notification
      @kind = notification.kind
      @lesson = notification.lesson
      @data = notification.data
    end

    def message
      words = URGENT.include?(@kind) && !coach? ? email : send(@kind)
      return unless words

      title, body, address = words
      alarm = coach? && COACH_ALARMS.include?(@kind)
      Message.new(kind: @kind, title: title, body: body, address: address, alarm: alarm, channel: channel(alarm))
    end

    private

    def channel(alarm)
      return "requests" if alarm || ANSWER.include?(@kind) || (URGENT.include?(@kind) && !coach?)

      "other"
    end

    # Whether the notice is the coach's, not the student's or parent's.
    def coach?
      return @coach if defined?(@coach)

      coach_profile = @lesson&.coach_profile || @notification.recurring_series&.coach_profile || group_class&.coach_profile
      @coach = coach_profile.present? && coach_profile.user_id == @notification.user_id
    end

    def group_class
      return @group_class if defined?(@group_class)

      @group_class = (GroupClass.find_by(id: @data["group_class_id"]) if @data["group_class_id"])
    end

    # The urgent email's subject, its lines and the page its button opens, for the person paying.
    def email
      message = Emails::Urgent.message(@notification)
      [ message.subject, message.lines.join(" "), message.url ]
    end

    # A coach's requests and reports. Each opens the Requests list, where it is answered.

    def booking_requested
      when_line = if @lesson.several_times?
        "at one of #{@lesson.times.size} times, the first on #{Copy.day_time(@lesson.times.first.starts_at)}"
      else
        "on #{Copy.day_time(@lesson.starts_at)}"
      end
      instead = " instead of the skipped #{Copy.day(Date.iso8601(@data['skipped_date']))} lesson" if @data["skipped_date"]
      [ "Booking request", "#{@lesson.learner.name} asked for a lesson #{when_line}#{instead}.", REQUESTS ]
    end

    # "Marcus Tan asked for weekly lessons, Saturdays at 9:00 am, from Sat 19 Dec."
    def series_requested
      series = @notification.recurring_series
      first = Time.zone.parse(@data.fetch("starts_at"))
      [ "Series request",
        "#{series.learner.name} asked for weekly lessons, #{Copy.weekday_plural(first.to_date.cwday)} at #{Copy.time(first)}, " \
        "from #{Copy.day(first)}.", REQUESTS ]
    end

    def reschedule_requested
      request = @lesson.reschedule_requests.where(status: "waiting").where.not(requested_by_id: @notification.user_id)
                       .order(:created_at).last
      who = Copy.first_name((request&.requested_by || @lesson.learner).name)
      [ "Reschedule request", "#{who} asked to move the lesson on #{Copy.day_time(@lesson.starts_at)} to #{new_time}.", REQUESTS ]
    end

    def student_weather_reported
      report = @lesson.student_weather_report or return
      who = Copy.first_name(report.reported_by.name)
      line = if report.stopped_at
        "#{who} reported that weather stopped play at #{Copy.time(report.stopped_at)} in the lesson on #{Copy.day(@lesson.starts_at)}."
      else
        "#{who} asks you to cancel the lesson on #{Copy.day_time(@lesson.starts_at)} for the weather."
      end
      [ "Weather report", "#{line} #{Coach::LessonDetailLines.student_weather_answer_by(report)}", REQUESTS ]
    end

    def no_show_reported
      report = @lesson.no_show_report or return
      [ "No-show report",
        "#{Copy.first_name(report.reported_by.name)} reported that you didn't show up for the lesson on " \
        "#{Copy.day_time(@lesson.starts_at)}. #{Coach::LessonDetailLines.no_show_answer_by(report)}", REQUESTS ]
    end

    # Only the coach's: the student's is the urgent email's words.
    def lesson_hold_lost
      [ "Payment not held",
        "#{payer}'s card can't be held for the lesson on #{Copy.day_time(@lesson.starts_at)} any more. " \
        "#{Coach::LessonDetailLines.lost_hold_answer_by(@lesson)}", REQUESTS ]
    end

    # Either side can open a disagreement; the other is told. Neither side's is an alarm, because the
    # coach's pop-up leaves disagreements out.
    def lesson_disagreed
      by = Copy.first_name(@data["by"])
      if coach?
        [ "Disagreement", "#{by} disagrees about the lesson on #{Copy.day_time(@lesson.starts_at)}. Send your side, then HiCoach decides.",
          REQUESTS ]
      else
        [ "Disagreement", "#{by} disagrees about #{whose} lesson on #{Copy.day_time(@lesson.starts_at)}. Send your side.",
          "/my/lessons/#{@lesson.id}/disagreement" ]
      end
    end

    # The student's, from the coach.
    def reschedule_proposed
      coach = Copy.first_name(@lesson.coach_profile.user.name)
      [ "#{coach} asked to move a lesson", "#{coach} asked to move #{whose} lesson on #{Copy.day_time(@lesson.starts_at)} to #{new_time}.",
        "/my/lessons/#{@lesson.id}" ]
    end

    # The coach's side of the urgent kinds a coach is told of too.

    def lesson_hold_failed
      line = "#{payer}'s payment couldn't be held, so the lesson with #{@lesson.learner.name} on #{Copy.day_time(@lesson.starts_at)} " \
             "is cancelled. Nothing was charged."
      line += " It was the third time, so the weekly lessons have stopped too." if @data["series_ended"]
      [ "Lesson cancelled", line, "/lessons/#{@lesson.id}" ]
    end

    def class_place_lost
      [ "Class place given up",
        "#{Copy.first_name(@data.fetch('payer_name'))}'s payment couldn't be held, so #{Copy.first_name(@data.fetch('learner_name'))}'s " \
        "place in #{@data.fetch('title')} on #{Copy.day_time(Time.zone.parse(@data.fetch('starts_at')))} is given up.",
        "/classes/#{@data.fetch('group_class_id')}" ]
    end

    def class_month_lost
      month = Date.iso8601(@data.fetch("month")).strftime("%B")
      [ "Class place given up",
        "#{month} wasn't paid for in time, so #{Copy.first_name(@data.fetch('learner_name'))}'s place in #{@data.fetch('title')} is given up.",
        "/classes/#{@data.fetch('group_class_id')}" ]
    end

    # "Rain near Farrer Park Tennis Centre in the last hour", "Before your 9:00 am lesson with Marcus Tan.":
    # the rain card's words (Rain::Notices.open_for).
    def rain_before_lesson
      event = @lesson || group_class or return
      [ Copy.rain_check_line(event.location_name, true), Copy.rain_notice_line(event),
        @lesson ? "/lessons/#{@lesson.id}" : "/classes/#{event.id}" ]
    end

    def payer = Copy.first_name(@lesson.payer.name)

    # "your", or "Chloe's" for a parent.
    def whose = Emails.whose(@lesson.learner, @notification.user)

    # The time a request to move a lesson asks for, as the student's Home says it: "Sun 20 Dec, 10:00 am",
    # "one of 3 new times", or with the later lessons a series change moves.
    def new_time
      times = Array(@data["times"])
      return "one of #{times.size} new times" if times.size > 1

      line = Copy.day_time(Time.zone.parse(@data.fetch("starts_at")))
      case @data["scope"]
      when "all_later" then "#{line}, and every later lesson with it"
      when "until" then "#{line}, and the lessons up to #{Copy.day(Date.iso8601(@data.fetch('until_on')))} with it"
      else line
      end
    end
  end
end
