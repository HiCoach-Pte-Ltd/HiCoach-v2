module Student
  module App
    # The one shape a lesson takes on the app's Home and Lessons: when it is, what it is, whose it is, and one
    # short line about what is asked or waited for. Built from what Agenda finds. The Lessons tab of
    # hicoach.app shows the same cards (web: true), each with the page it opens there (path).
    class Cards
      # Every card's start is Singapore time, so the text sorts as the times do.
      def self.by_date(cards) = cards.sort_by { _1[:starts_at] }

      def initialize(user, now:, web: false)
        @user = user
        @now = now
        @web = web
      end

      # A confirmed lesson, or a place in a group class.
      def booked(record)
        line = "Stopped by weather." if Agenda.stopped?(record)
        return lesson(record, line: line) if record.is_a?(Lesson)

        group_class(record.group_class, record.learner, state: "booked", line: line)
      end

      # "Daniel disagrees. Send your side."
      def disagreement(record)
        line = "#{Words.coach(record)} disagrees. Send your side."
        return lesson(record, state: "waiting_for_you", line: line) if record.is_a?(Lesson)

        group_class(record.group_class, record.learner, state: "waiting_for_you", line: line)
      end

      # A lesson, or a weekly lesson, the coach sent. Its id is the link's code, which opens it.
      def link(link)
        first = link.first_lesson
        lesson(first, state: "waiting_for_you", line: "Accept this #{'weekly ' if link.recurring_series_id}lesson?")
          .merge(kind: "lesson_link", id: link.display_code, **web_path("/l/#{link.display_code}"))
      end

      # The same, sent to the child's other parent: "Waiting for Lisa".
      def other_parents_link(link)
        link(link).merge(state: "waiting_for_coach", line: nil, status: "Waiting for #{Copy.first_name(link.first_lesson.payer.name)}")
      end

      # The coach asks to move it: "Move to Mon 14 Dec, 5:00 pm?"
      def coach_move(request)
        lesson(request.lesson, state: "waiting_for_you", line: "Move to #{new_time(request)}?")
      end

      # The family asked to move it: "Asked to move to Sun 13 Dec, 7:00 am."
      def own_move(request)
        lesson(request.lesson, state: "waiting_for_coach", line: "Asked to move to #{new_time(request)}.")
      end

      # A booking the coach hasn't answered (Agenda::Request).
      def request(request)
        record = request.record
        return lesson(record, state: "waiting_for_coach", line: request_line(record, request.series)) if record.is_a?(Lesson)

        weekly(record, request.starts_at, state: "waiting_for_coach", line: every(request.starts_at))
      end

      # Something asked for that wasn't booked, and why (Agenda#not_booked). Its page has "Pick another time".
      def not_booked(notice, record)
        line = case notice.kind
        when "time_taken" then record.is_a?(Lesson) ? Payments::TakenEarly.said(LessonPage::TAKEN_LINE, record) : LessonPage::TAKEN_LINE
        when "request_expired" then "#{Words.coach(record)} didn't answer in time."
        else "#{Words.coach(record)} couldn't take this time."
        end
        return lesson(record, state: "not_booked", line: line) if record.is_a?(Lesson)

        weekly(record, record.first_starts_at, state: "not_booked", line: line)
      end

      # A week with no lesson that another time can be picked for (SkippedWeeks::Week). In the app, api_path is
      # the screen that picks it (GET /api/v1/student/skipped_weeks/:id).
      def skipped_week(week)
        card(kind: "skipped_week", id: week.id, state: "skipped", starts_at: week.starts_at, length: "No lesson",
             title: Words.lesson(week.series), learner: week.series.learner, coach: Words.coach(week.series),
             place: nil, line: "Pick another time by #{Copy.day(week.pick_by)}.", path: SkippedWeekPage.path(week))
          .merge(@web ? {} : { api_path: "/api/v1/student/skipped_weeks/#{week.id}" })
      end

      # A place in line for a full class (Agenda::Wait), or one with a place to take now, as the class's page says.
      def wait(wait)
        free = GroupClasses::Page.new(wait.group_class, @user, now: @now).place_free_for?(wait.record)
        who = wait.record.learner.user_id == @user.id ? "You're" : "#{Copy.first_name(wait.record.learner.name)} is"
        group_class(wait.group_class, wait.record.learner, state: "waiting_list",
                    line: free ? "There's a place now. Open the class to take it." : "Full. #{who} on the waiting list.",
                    path: "/g/#{wait.group_class.shared_code}")
      end

      private

      def weekly(series, starts_at, state:, line:)
        card(kind: "weekly_request", id: series.id, state: state, starts_at: starts_at,
             length: Copy.duration(series.duration_minutes), title: Words.lesson(series), learner: series.learner,
             coach: Words.coach(series), place: Places.line(series), line: line, path: "/home/requests/#{series.id}")
      end

      def lesson(record, state: "booked", line: nil)
        card(kind: "lesson", id: record.id, state: state, starts_at: record.starts_at,
             length: Copy.duration(record.duration_minutes), title: Words.lesson(record), learner: record.learner,
             coach: Words.coach(record), place: Places.line(record), line: line, path: "/home/lessons/#{record.id}")
      end

      def group_class(record, learner, state:, line: nil, path: nil)
        card(kind: "group_class", id: record.id, state: state, starts_at: record.starts_at,
             length: Copy.duration(record.duration_minutes), title: Words.group_class(record), learner: learner,
             coach: Words.coach(record), place: state == "waiting_list" ? record.location_name : Places.line(record), line: line,
             path: path || (::Student::Home.class_path(record, every_week.include?([ record.group_class_series_id, learner.id ])) if @web))
      end

      # place: what the card says when it has no line. status: the label "Waiting for Daniel", or nil.
      def card(kind:, id:, state:, starts_at:, length:, title:, learner:, coach:, place:, line:, path:)
        { kind: kind, id: id, state: state, starts_at: starts_at.in_time_zone.iso8601, day: Words.day(starts_at, @now),
          time: Copy.time(starts_at), length: length, title: title, who: Words.who(learner, @user), place: place, line: line,
          status: ("Waiting for #{coach}" if state == "waiting_for_coach") }.merge(web_path(path))
      end

      def web_path(path) = @web ? { path: path } : {}

      # The weekly classes they come to every week: [class series, learner] (Student::Home.class_path).
      def every_week = @every_week ||= Family.members(@user).confirmed.pluck(:group_class_series_id, :learner_id)

      # "Every Wednesday.", "2 other times offered.", "Instead of Sat 26 Dec."; nil for a plain booking.
      def request_line(lesson, series)
        others = lesson.times.size - 1
        [ (every(lesson.starts_at) if series),
          ("#{others} other #{'time'.pluralize(others)} offered." if others.positive?),
          ("Instead of #{Copy.day(SkippedWeeks.made_up_starts_at(lesson))}." if lesson.make_up?) ].compact.join(" ").presence
      end

      def every(starts_at) = "Every #{starts_at.in_time_zone.strftime('%A')}."

      # "Mon 14 Dec, 5:00 pm", "one of 3 new times", "Sun 13 Dec, 7:00 am, with every later lesson".
      def new_time(request)
        return "one of #{request.times.size} new times" if request.several_times?

        line = Copy.day_time(request.new_starts_at)
        case request.scope
        when "all_later" then "#{line}, with every later lesson"
        when "until" then "#{line}, with the lessons up to #{Copy.day(request.until_on)}"
        else line
        end
      end
    end
  end
end
