module Push
  class Words
    # Bookings, weekly lessons, moving a lesson and lesson links: the family told the coach's answer, the
    # side that asked to move a lesson told the other side's, the coach told what a student did with a
    # link, and the parent who pays told what the other parent changed.
    module Requests
      private

      # The link page's words once a lesson is confirmed ("Your lesson is booked"). A booking that asked
      # for a group class became that class.
      def booking_accepted
        return unless @lesson

        if group_class
          return [ "#{whose.upcase_first} class is booked", "#{coach_first} accepted #{whose} class on #{Copy.day_time(group_class.starts_at)}.",
                   "/my/classes/#{group_class.id}" ]
        end
        [ "#{whose.upcase_first} lesson is booked", "#{coach_first} accepted #{whose} lesson on #{Copy.day_time(@lesson.starts_at)}.",
          "/my/lessons/#{@lesson.id}" ]
      end

      # The coach booked a lesson the student had agreed to, as confirmed (Lessons::BookConfirmed): one
      # lesson, or a weekly lesson, told with its first lesson.
      def lesson_booked_by_coach
        return unless @lesson

        # Moved before this was sent: free to cancel until another time.
        until_when = @lesson.starts_at == at("starts_at") ? at("free_until") : @lesson.free_to_cancel_until
        free = "Free to cancel until #{Copy.day_time(until_when)}."
        if series
          return [ "#{whose.upcase_first} weekly lesson is booked",
                   "#{coach_first} booked #{whose} weekly lesson, #{Prices::Lines.series_when(series)} from #{Copy.day(@lesson.starts_at)}. " \
                   "#{free} It is paid with your credit, and by card once the credit runs out.", "/my/lessons/#{@lesson.id}" ]
        end
        [ "#{whose.upcase_first} lesson is booked",
          "#{coach_first} booked #{whose} lesson on #{Copy.day_time(@lesson.starts_at)}, paid with your credit. #{free}",
          "/my/lessons/#{@lesson.id}" ]
      end

      # The coach sent a lesson or a weekly lesson to accept (LessonLinks::Create), or a week of a weekly lesson
      # went to them that way because nothing pays for it (Series::WeekAsLink). It opens the link's page, as its reminders do.
      def lesson_link_sent
        link = @lesson&.lesson_link || series&.lesson_link or return

        if link.recurring_series_id
          return [ "#{coach_first} sent you a weekly lesson to accept",
                   "#{whose.upcase_first} weekly lesson, #{Prices::Lines.series_when(series)} from #{Copy.day(@lesson.starts_at)}, " \
                   "isn't booked until you accept it.", link.url ]
        end
        when_line = "lesson on #{Copy.day_time(@lesson.starts_at)}"
        body = if series
          "Your credit doesn't cover #{whose} #{when_line}, and you have no saved card. Accept it and pay to keep it."
        else
          "#{whose.upcase_first} #{when_line} isn't booked until you accept it."
        end
        [ "#{coach_first} sent you a lesson to accept", body, link.url ]
      end

      # A week of a weekly lesson the coach booked as confirmed went to the student as a lesson link:
      # the credit doesn't cover it and they have no saved card (Series::WeekAsLink).
      def week_sent_as_link
        return unless @lesson

        payer = Copy.first_name(@data.fetch("payer_name"))
        whose_lesson = @data["learner_name"] == @data["payer_name"] ? "the" : "#{Copy.first_name(@data['learner_name'])}'s"
        [ "Lesson sent as a lesson link",
          "#{payer}'s credit doesn't cover #{whose_lesson} lesson on #{Copy.day_time(at('starts_at'))}, and #{payer} has no saved card. " \
          "It was sent to #{payer} as a lesson link to accept and pay.", "/lessons/#{@lesson.id}" ]
      end

      # "Daniel couldn't take this time" (the lesson page), and the coach's other times (spec, "Booking a lesson").
      def booking_declined
        return unless @lesson

        again, address = pick_again("another", @lesson.starts_at)
        [ not_booked(@lesson.starts_at), "#{coach_first} couldn't take #{whose} #{noun_asked} #{times_asked(@lesson.starts_at)}. Nothing is charged. #{again}", address ]
      end

      # The coach accepted someone else, or made a class, for the time a booking, a weekly request, a lesson link or a request
      # to move a lesson wanted (the link page's "This time has been taken"). A lesson that was to move stays.
      def time_taken
        wanted = Copy.day_time(at("starts_at"))
        if @lesson&.status == "confirmed"
          return [ "This time has been taken", "#{wanted} with #{coach_first} was taken first, so #{whose} lesson stays on " \
                                               "#{Copy.day_time(@lesson.starts_at)}.", "/my/lessons/#{@lesson.id}" ]
        end
        return unless coach_profile

        again, address = pick_again("a new", at("starts_at"))
        [ "This time has been taken", "#{wanted} with #{coach_first} was taken before it was confirmed. Nothing is charged. #{again}", address ]
      end

      # A locked phone shows little more than the title, so it says which day: "Lesson on Tue 15 Dec not booked".
      # Not when several times were asked for: it would read as if the others could still be.
      def not_booked(starts_at)
        "#{noun_asked.upcase_first}#{" on #{Copy.day(starts_at)}" unless @lesson&.several_times?} not booked"
      end

      def times_asked(starts_at)
        return "on #{Copy.day_time(starts_at)}" unless @lesson&.several_times?

        "at #{@lesson.times.size == 2 ? 'either' : 'any'} of the #{@lesson.times.size} times asked for"
      end

      # The coach didn't answer by the deadline, so the booking or the weekly request is cancelled.
      def request_expired
        return unless coach_profile

        again, address = pick_again("another", at("starts_at"))
        weekly = series && !@lesson
        what = weekly ? asked_for_weekly : noun_asked
        time = weekly ? "from #{Copy.day(at('starts_at'))}" : times_asked(at("starts_at"))
        [ weekly ? "#{what.upcase_first} not booked" : not_booked(at("starts_at")),
          "#{coach_first} didn't answer in time, so #{whose} #{what} #{@lesson&.several_times? ? "isn't booked #{time}" : "#{time} #{what.end_with?('lessons') ? "aren't" : "isn't"} booked"}. Nothing is charged. #{again}", address ]
      end

      # "Your weekly lesson is booked" (the link page), with the weeks skipped because the time is taken
      # and, for weekly lessons that stop for a class, when they stop. A weekly request for a group class
      # became that class.
      def series_accepted
        return unless series

        first = at("starts_at") if @data["starts_at"]
        noun = group_class ? "class" : "lesson"
        line = "#{coach_first} accepted #{whose} weekly #{noun}, #{Prices::Lines.series_when(series)}#{", from #{Copy.day(first)}" if first}."
        skipped = Array(@data["skipped_dates"]).map { Copy.day(Date.iso8601(_1)) }
        body = [ line, ("Skipped: #{skipped.join(', ')}." if skipped.any?), @data["line"] ].compact.join(" ")
        lesson = series.lessons.find_by(starts_at: first) if first
        address = if group_class then "/my/classes/#{group_class.id}"
        elsif lesson then "/my/lessons/#{lesson.id}"
        else "/my/lessons"
        end
        [ "#{whose.upcase_first} weekly #{noun} is booked", body, address ]
      end

      def series_declined
        return unless series

        [ "#{asked_for_weekly.upcase_first} not booked", "#{coach_first} couldn't take #{whose} #{asked_for_weekly}, #{Prices::Lines.series_when(series)}. Nothing is charged. " \
                                       "Pick another time on #{coach_first}'s booking page.", booking_page(series.first_starts_at) ]
      end

      # What the student asked for: a lesson or a group class, or one every week.
      def noun_asked = @lesson&.for_class? ? "class" : "lesson"
      def asked_for_weekly = series.for_class? ? "weekly class" : "weekly lessons"

      # Home's card for a skipped week: "Daniel is away. Pick another time by Sat 23 Jan."
      def week_skipped
        return unless series

        usual = Date.iso8601(@data.fetch("usual_date"))
        record = series.series_weeks.where(status: "skipped").find { _1.usual_starts_at.in_time_zone.to_date == usual } or return
        week = SkippedWeeks.week(record, Time.current)
        reason = Student::SkippedWeekPage.reason(week || SkippedWeeks::Week.new(record: record, series: series, starts_at: nil,
                                                                                 ends_at: nil, pick_by: nil), user).upcase_first
        day = Copy.day(on("date"))
        title = whose == "your" ? "No lesson on #{day}" : "No lesson for #{Family.first_name(series.learner.name, user)} on #{day}"
        return [ title, reason, "/my/lessons" ] unless week

        [ title, "#{reason} Pick another time by #{Copy.day(week.pick_by)}.", "/my/weeks/#{week.id}" ]
      end

      # The side that asked to move a lesson hears the other side's answer.

      def reschedule_accepted
        return unless @lesson

        request = answered("accepted")
        moved = request ? moved_time(request) : Copy.day_time(at("starts_at"))
        skipped = Array(@data["skipped_dates"]).map { Copy.day(Date.iso8601(_1)) }
        day = Copy.day(request ? request.new_starts_at : at("starts_at"))
        [ "Lesson moved to #{day}", [ "#{answerer(request)} accepted the new time for #{answered_ref(request)}: #{moved}.",
                                      ("Skipped: #{skipped.join(', ')}." if skipped.any?) ].compact.join(" "), lesson_screen ]
      end

      def stays_on(starts_at) = "Lesson stays on #{Copy.day(starts_at)}"

      def reschedule_declined
        return unless @lesson

        request = answered("declined")
        [ stays_on(@lesson.starts_at), "#{answerer(request)} declined the new time, so #{answered_ref(request)} stays on " \
          "#{Copy.day_time(@lesson.starts_at)}.", lesson_screen ]
      end

      def reschedule_lapsed
        return unless @lesson

        [ stays_on(at("lesson_starts_at")), "#{answerer(nil)} didn't answer in time, so #{answered_ref(nil)} stays on " \
          "#{Copy.day_time(at('lesson_starts_at'))}.", lesson_screen ]
      end

      # The coach's own request to move a lesson, given up when the coach accepted someone else for that time.
      def reschedule_withdrawn
        return unless @lesson

        [ stays_on(@lesson.starts_at), "#{coach_first} can't move #{whose} lesson to #{Copy.day_time(at('starts_at'))} any more, so it stays on " \
          "#{Copy.day_time(@lesson.starts_at)}.", "/my/lessons/#{@lesson.id}" ]
      end

      # The latest request to move this lesson that was answered so.
      def answered(status)
        @lesson.reschedule_requests.where(status: status).order(:answered_at, :created_at).last
      end

      # Who answered: the coach, for the family; for the coach, the one who answered, else who pays.
      def answerer(request)
        return coach_first unless coach?

        Copy.first_name((request&.answered_by || @lesson.payer).name)
      end

      # The lesson an answer is about. The coach reads "the lesson" when its student is the one who answered, so the
      # sentence doesn't name them twice.
      def answered_ref(request)
        coach? && (request&.answered_by || @lesson.payer)&.id == learner.user_id ? "the lesson" : lesson_ref
      end

      def moved_time(request) = with_later(Copy.day_time(request.new_starts_at), request.scope, request.until_on)

      # The coach's lesson links.

      # As the decline's words have it (LessonLinks::Decline.coach_line): "Lisa accepted Chloe's lesson on
      # Sat 19 Dec, 9:00 am.", "Lisa accepted the weekly lesson, Saturdays at 11:00 am, from Sat 19 Dec."
      def link_confirmed
        first = at("starts_at")
        whose_lesson = @data["learner_name"] == @data["payer_name"] ? "the" : "#{Copy.first_name(@data['learner_name'])}'s"
        what = if series then "#{whose_lesson} weekly lesson, #{Copy.weekday_plural(first.to_date.cwday)} at #{Copy.time(first)}, from #{Copy.day(first)}"
        else "#{whose_lesson} lesson on #{Copy.day_time(first)}"
        end
        lesson = @lesson || series&.lessons&.find_by(starts_at: first)
        [ "Lesson link accepted", "#{Copy.first_name(@data.fetch('payer_name'))} accepted #{what}.", lesson ? "/lessons/#{lesson.id}" : "/schedule" ]
      end

      def link_declined
        [ "Lesson link declined", @data.fetch("line"), @lesson ? "/lessons/#{@lesson.id}" : "/schedule" ]
      end

      # The link closed because the time was booked first, by someone else or by the coach accepting a request.
      def link_taken
        return unless @lesson

        [ "Lesson link closed", "Your lesson link for #{Copy.first_name(@data.fetch('learner_name'))} on #{Copy.day_time(at('starts_at'))} has closed: " \
                                "someone else booked that time.", "/lessons/#{@lesson.id}" ]
      end

      # Nobody accepted the link by the lesson's end (LessonLinks::Expire). The link never held the time, so the words
      # say it isn't booked, not that the time is free again.
      def link_expired
        first = at("starts_at")
        who = @data["student_name"] ? "#{Copy.first_name(@data['student_name'])} didn't accept" : "Nobody accepted"
        unless @data["weekly"]
          return unless @lesson

          return [ "Lesson link not accepted in time", "#{who} the lesson on #{Copy.day_time(first)} in time, so it wasn't booked.", "/lessons/#{@lesson.id}" ]
        end

        [ "Weekly lesson not accepted in time", "#{who} your weekly lesson, #{Copy.weekday_plural(first.to_date.cwday)} at #{Copy.time(first)}, in time, " \
                                                "so none of its lessons are booked. Send a new link if you still want it.", "/schedule" ]
      end

      # Whoever's card was charged early for a lesson link that isn't their lesson now (LessonLinks::MoneyBack). True whether it
      # closed or someone else accepted it. They can't open the lesson, so it opens their credit.
      def link_money_back
        return unless coach_profile

        first = at("starts_at")
        what = @data["weekly"] ? "Your weekly lesson with #{coach_first}, #{Copy.weekday_plural(first.to_date.cwday)} at #{Copy.time(first)}, isn't booked." \
          : "Your lesson with #{coach_first} on #{Copy.day_time(first)} isn't booked."
        [ @data["weekly"] ? "Weekly lesson not booked" : "Lesson on #{Copy.day(first)} not booked", "#{what} #{@data.fetch('line')}", "/my/packages" ]
      end

      # The other parent changed a lesson or weekly request the parent told pays for (Family::CHANGES).
      def lesson_changed_by_parent
        parent = Copy.first_name(@data.fetch("parent_name"))
        child = Family.first_name(@data.fetch("learner_name"), user)
        lesson = "#{child}'s lesson on #{Copy.day_time(at('starts_at'))}"
        new_time = with_later(Copy.day_time(at("new_starts_at")), @data["scope"], @data["until_on"]) if @data["new_starts_at"]
        several = Array(@data["times"]).size
        line =
          case @data.fetch("change")
          when "cancelled" then parent_cancelled(parent, child, lesson)
          when "asked_to_move" then "#{parent} asked #{coach_first} to move #{lesson} to #{several > 1 ? "one of #{several} new times" : new_time}."
          when "accepted_move" then "#{parent} accepted #{coach_first}'s new time for #{child}'s lesson: #{new_time}."
          when "declined_move" then "#{parent} declined #{coach_first}'s new time for #{lesson}."
          when "took_back" then "#{parent} took back the request for #{@lesson ? lesson : "#{child}'s weekly lessons"}."
          when "asked_for_another_time"
            "#{parent} asked #{coach_first} for another time instead of #{child}'s skipped lesson on #{Copy.day(on('skipped_date'))}."
          end
        [ "#{parent} changed #{child}'s lesson", line, @lesson ? "/my/lessons/#{@lesson.id}" : "/my/lessons" ]
      end

      def parent_cancelled(parent, child, lesson)
        what = @data["scope"] == "all_later" ? "#{child}'s weekly lessons from #{Copy.day(at('starts_at'))} on" : lesson
        # One late lesson has its cost_line (Lessons::CancelByStudent), but not in a notice from before 24 Dec 2026.
        late = if Array(@data["lessons"]).one? { _1["charged"] } then @data["cost_line"] || "It was a late cancellation, so the lesson is charged."
        else late_line
        end
        [ "#{parent} cancelled #{what}.", late ].compact.join(" ")
      end
    end
  end
end
