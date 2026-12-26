module Push
  class Words
    # Holidays and families: the coach's holiday told to the families it cancels lessons for, a student's
    # holiday told to the coach and the family, a parent joining or removed, a coach's new review, and a
    # person's own Google Calendar that HiCoach can't reach any more.
    # Dates and lines are the holiday screens' (Coach::HolidayLines).
    module People
      private

      # "Daniel is away Mon 14 – Thu 17 Dec. Cancelled Mon 14 Dec. Lessons resume Mon 21 Dec."
      def coach_holiday
        lessons = Lesson.where(id: @data["cancelled_lessons"]).includes(:learner).order(:starts_at).to_a
        off = lessons.select { _1.status == "cancelled" }
        weeks = Array(@data["cancelled_weeks"])
        weeks_off = weeks.any? ? still_skipped(weeks) : []
        return still_cancelled(off, weeks_off) if @notification.coach_holiday.nil? || off != lessons || weeks_off != weeks

        [ "#{coach_first} is away",
          [ "#{coach_first} is away #{Coach::HolidayLines.range(on('starts_on'), on('ends_on'))}.",
            ("#{holiday_dates_line(cancelled: 'skipped_dates')} Nothing is charged." if @data["skipped_dates"].present?),
            holiday_credit_gone(dates("skipped_dates")),
            *resume_lines ].compact.join(" ").then { holiday_money(_1) }.then { [ _1, *holiday_classes ].join(" ") }, "/my/lessons" ]
      end

      # Credit past its last day for the lessons the holiday cancelled on these days.
      def holiday_credit_gone(days)
        Credits.gone_line(holiday_lessons(days), now: Time.current)
      end

      # The coach took the holiday away, or made it shorter, before this was sent. Weekly lessons are then back on, but a
      # lesson that isn't weekly, one within 24 hours and a group class stay cancelled, and nothing else tells them so.
      # weeks: those whose lesson wasn't made yet.
      def still_cancelled(lessons, weeks)
        lines = lessons.map { |lesson| Payments::TakenEarly.said("#{named(lesson.learner.name).upcase_first} lesson on #{Copy.day_time(lesson.starts_at)} is cancelled. Nothing is charged.", lesson) }
        lines += weeks.group_by { _1["learner_name"] }.map do |name, theirs|
          "#{lessons_line({ 'name' => name, 'off' => theirs.map { |week| Time.zone.parse(week['starts_at']).to_date.iso8601 } }, 'off', 'cancelled')} Nothing is charged."
        end
        lines += holiday_classes
        return if lines.empty? || holiday_coach.nil?

        what = lessons.empty? && weeks.empty? ? "class" : "lesson"
        [ lines.one? && weeks.size < 2 ? "A #{what} with #{holiday_coach} is cancelled" : "#{what.pluralize.capitalize} with #{holiday_coach} are cancelled", lines.join(" "), "/my/lessons" ]
      end

      def still_skipped(weeks)
        skipped = SeriesWeek.where(status: "skipped", recurring_series_id: weeks.map { _1["series_id"] }.uniq).pluck(:recurring_series_id, :usual_starts_at)
        weeks.select { skipped.include?([ _1["series_id"], Time.zone.parse(_1["usual_starts_at"]) ]) }
      end

      # Money already taken from their card for a lesson the holiday cancelled came back as credit: said in place of
      # "Nothing is charged.", as a notice about one lesson says it (Words#message). days: only the lessons on these, for a
      # holiday that was changed: the others were told of before.
      def holiday_money(body, days: nil, lessons: holiday_lessons(days))
        said = lessons.reduce(body) do |words, lesson|
          next Payments::TakenEarly.said(words, lesson) unless lesson.old_app_money_back?

          "#{words} #{Copy.old_app_money_back("#{named(lesson.learner.name).upcase_first} lesson on #{Copy.day(lesson.starts_at)}")}"
        end
        # Another lesson's money can have the place of "Nothing is charged." already.
        return said if said.include?(CardPayment::STILL_CHECKING) || lessons.none? { Payments::TakenEarly.unsure?(_1) }

        "#{said} #{CardPayment::STILL_CHECKING}"
      end

      # Their lessons the holiday cancelled; none once it is removed.
      def holiday_lessons(days)
        return [] unless @notification.coach_holiday_id

        Lesson.where(payer: user, id: Cancellation.where(coach_holiday_id: @notification.coach_holiday_id).select(:lesson_id)).order(:starts_at)
              .select { days.nil? || days.include?(_1.starts_at.in_time_zone.to_date) }
      end

      # The review's line for a told student: "Back on Thu 24 Dec.", "Cancelled Thu 31 Dec.", or both. The email says
      # nothing once every lesson that was back on is cancelled again.
      def coach_holiday_removed
        coach = holiday_coach or return
        days = holiday_dates_line
        return if @hours && days.blank?

        [ "#{coach}'s holiday is off", [ "#{coach} removed the holiday from #{Copy.day(on('starts_on'))}.", days, back_paid_line ].compact_blank.join(" "),
          "/my/lessons" ]
      end

      def coach_holiday_changed
        coach = holiday_coach or return
        [ "#{coach}'s holiday dates changed",
          [ "#{coach} is now away #{Coach::HolidayLines.range(on('starts_on'), on('ends_on'))}.", holiday_dates_line,
            holiday_credit_gone(dates("cancelled_dates")), back_paid_line ].compact_blank.join(" ")
            .then { holiday_money(_1, days: dates("cancelled_dates")) }
            .then { [ _1, *holiday_classes ].join(" ") },
          "/my/lessons" ]
      end

      # How the lessons that are back on are paid, for the one who pays. Not one that is cancelled again since.
      def back_paid_line
        lessons = Lesson.where(id: Array(@data["back_lessons"]), payer: user, status: "confirmed").order(:starts_at).to_a unless coach?
        ::Lessons::Payment.paid_with_line(lessons, now: Time.current) if lessons.present?
      end

      # The group classes it took too, in their own notice's words, which needn't say again that the coach is away.
      def holiday_classes
        Array(@data["classes"]).filter_map do |data|
          about = Notification.new(user: user, kind: "class_cancelled", data: data, created_at: @notification.created_at)
          Words.for(about)&.body&.sub("#{holiday_coach} is away then. ", "")
        end
      end

      # Removing a holiday deletes it, so the notice carries the coach's name.
      def holiday_coach
        name = @data["coach_name"] || coach_profile&.user&.name
        Copy.first_name(name) if name
      end

      # "Back on Thu 24 Dec. Cancelled Thu 31 Dec." for someone's own lessons. With a child's among them, whose each is:
      # "Chloe's lesson on Thu 24 Dec is back on. Max's lessons on Thu 31 Dec and Fri 1 Jan are cancelled."
      def holiday_dates_line(cancelled: "cancelled_dates")
        lessons = @hours ? Lesson.where(id: Array(@data["back_lessons"])).includes(:learner).order(:starts_at).to_a : []
        told = lessons.map { [ _1.learner.name, _1.starts_at.in_time_zone.to_date.iso8601 ] }
        back = lessons.select { _1.status == "confirmed" }
                      .map { "#{named(_1.learner.name).upcase_first} lesson on #{Copy.day_time(_1.starts_at)} is back on." }
        unless holiday_children?
          return [ *back, Coach::HolidayLines.changed(back: dates("back_dates") - told.map { |_, day| Date.iso8601(day) }, cancelled: dates(cancelled)) ].compact_blank.join(" ")
        end

        days = @data["learners"].map { |learner| learner.merge("back" => Array(learner["back"]).reject { |day| told.include?([ learner["name"], day ]) }) }
        [ *back, *days.flat_map { [ lessons_line(_1, "back", "back on"), lessons_line(_1, "cancelled", "cancelled") ] } ].compact.join(" ")
      end

      def lessons_line(learner, key, now)
        days = Array(learner[key]).map { Copy.day(Date.iso8601(_1)) }
        return if days.empty?

        "#{named(learner['name']).upcase_first} #{days.one? ? 'lesson' : 'lessons'} on #{days.uniq.to_sentence} #{days.one? ? 'is' : 'are'} #{now}."
      end

      def resume_lines
        return [ ("Lessons resume #{Copy.day(on('resume_on'))}." if @data["resume_on"]) ].compact unless holiday_children?

        @data["learners"].select { _1["resume_on"] }
                         .map { "#{named(_1['name']).upcase_first} lessons resume #{Copy.day(Date.iso8601(_1['resume_on']))}." }
      end

      def holiday_children? = Array(@data["learners"]).any? { _1["name"] != user.name }

      # Google stopped HiCoach's access (GoogleCalendar::Access), or the iPhone's sign-in ended (PhoneCalendars.tell_ended).
      # It opens the calendar screen, where it is connected or turned on again.
      def calendar_access_lost
        stops = if coach? then "Busy times there no longer block bookings, and new lessons don't go into it."
        else "\"Busy for you\" no longer shows when you book, and new lessons don't go into it."
        end
        title, line = if @data["iphone"]
          [ "Apple Calendar is off", "Your iPhone was signed out of HiCoach. #{stops} Turn it on again on your iPhone to fix this." ]
        else
          [ "Google Calendar is disconnected", "Google stopped HiCoach's access. #{stops} Connect it again to fix this." ]
        end
        [ title, line, coach? ? "/settings/calendar" : "/my/account/calendar" ]
      end

      # The coach's iPhone has sent nothing for 3 days (PhoneCalendars.tell_quiet). Opening HiCoach there is enough when it
      # only wasn't opened; with calendar access taken away, or on a new iPhone, the screen it opens says what to do.
      def calendar_quiet
        [ "Open HiCoach on your iPhone", "Your iPhone last sent your busy times on #{Copy.day(on('sent_on'))}. Times you've added " \
                                         "to its calendar since can still be booked. Open HiCoach there, then check under Calendar that they were sent today.", "/settings/calendar" ]
      end

      # The notices keep no Google account and no number: the screen each opens shows it.
      def google_calendar_connected
        [ @data["another"] ? "Another Google Calendar is connected" : "Google Calendar is connected",
          "Your lessons go into it now#{', and busy times there block bookings' if coach?}. Open this to see which Google account it is, or to disconnect it.",
          coach? ? "/settings/calendar" : "/my/account/calendar" ]
      end

      def whatsapp_number_changed
        [ "Your WhatsApp number was changed", "#{coach? ? 'Students' : 'Coaches'} now reach you at the new one. Open this to check the number, or to change it.",
          coach? ? "/settings/whatsapp-number" : "/my/account/whatsapp-number" ]
      end

      # A student's holiday, set by the student, a parent or the coach. The coach's address is Students
      # away (the holiday outlook), in the month the holiday starts; the family's is their Holidays.

      def student_holiday_set
        by = Copy.first_name(@data.fetch("set_by_name"))
        line = [ "#{by} set a holiday#{holiday_for(@data.fetch('set_by_name'))}, #{Coach::HolidayLines.range(on('starts_on'), on('ends_on'))}.",
                 holiday_changes_line(back: []), late_line, *free_lines ]
        [ "Holiday set", line.compact_blank.join(" "), holiday_screen("starts_on") ]
      end

      def student_holiday_changed
        [ "Holiday dates changed", [ "#{holiday_changer} changed #{holiday_whose} holiday to " \
                                     "#{Coach::HolidayLines.range(on('starts_on'), on('ends_on'))}.",
                                     holiday_changes_line(back: back_dates), late_line, back_paid_line ].compact_blank.join(" "), holiday_screen("starts_on") ]
      end

      def student_holiday_removed
        [ "Holiday removed", [ "#{holiday_changer} removed #{holiday_whose} holiday, " \
                               "#{Coach::HolidayLines.range(on('was_starts_on'), on('was_ends_on'))}.",
                               holiday_changes_line(back: back_dates), back_paid_line ].compact_blank.join(" "), holiday_screen("was_starts_on") ]
      end

      def holiday_screen(first_day) = coach? ? "/holiday/students-away?period=#{on(first_day).strftime('%Y-%m')}" : "/my/account/holidays"
      def holiday_changer = Copy.first_name(@data.fetch("changed_by_name"))

      # " for Chloe", " for you", or nothing when the one away set it.
      def holiday_for(by_name)
        names = Array(@data.fetch("learner_names"))
        return "" if names.empty? || names == [ by_name ]

        " for #{names.map { Family.own_name?(_1, user) ? 'you' : Family.first_name(_1, user) }.to_sentence}"
      end

      # "your", "Chloe's", or "the" when the one away changed it.
      def holiday_whose
        name = Array(@data.fetch("learner_names")).first
        name == @data["changed_by_name"] ? "the" : named(name)
      end

      def back_dates = dates("back_dates") + Array(@data["back_classes"]).map { Time.zone.parse(_1.fetch("starts_at")).to_date }

      # "Cancelled Sat 26 Dec." for the lessons, the weeks with no lesson made yet and the class places.
      def holiday_changes_line(back:)
        cancelled = Array(@data["lessons"]).map { Time.zone.parse(_1.fetch("starts_at")).to_date } + dates("skipped_dates") +
                    Array(@data["classes"]).map { Time.zone.parse(_1.fetch("starts_at")).to_date }
        Coach::HolidayLines.changed(back: back.sort, cancelled: cancelled.sort)
      end

      # To the family, when the holiday cost nothing: "Nothing is charged.", and what the coach's own holiday says after it
      # or in its place (coach_holiday). Nothing about money that came back to the other parent.
      def free_lines
        lessons, classes = %w[lessons classes].map { Array(@data[_1]) }
        return if coach? || (lessons + classes + dates("skipped_dates")).empty?
        return if lessons.any? { _1["charged"] || _1["id"].nil? } || classes.any? { _1["paid"] }

        theirs, others = Lesson.where(id: lessons.pluck("id")).order(:starts_at).partition { _1.payer_id == user.id }
        return if others.any? { Payments::TakenEarly.came_back?(_1) || Payments::TakenEarly.unsure?(_1) || _1.old_app_money_back? }

        nothing = classes.any? { _1["checking"] } ? CardPayment::STILL_CHECKING : "Nothing is charged."
        holiday_money([ nothing, Credits.gone_line(theirs, now: Time.current) ].compact.join(" "), lessons: theirs)
      end

      # The lessons the holiday cancelled late, which are charged: "The lesson on Wed 23 Dec is a late cancellation,
      # so it is charged.", or that a promo code took off the whole price. A class place given up late has its own
      # notice (class_late_charge).
      def late_line
        return waived_line if @data["waived"]

        free, charged = Array(@data["lessons"]).select { _1["charged"] }.partition { _1["free_code"] }
        [ (late_lessons(charged, ", so #{charged.one? ? 'it is' : 'they are'} charged.") if charged.any?),
          (late_lessons(free, ". #{Copy.code_paid_all(*free.map { _1['free_code'] }.uniq)}") if free.any?) ].compact.join(" ").presence
      end

      def late_lessons(lessons, then_what)
        days = lessons.map { Time.zone.parse(_1.fetch("starts_at")).to_date }.sort.map { Copy.day(_1) }.uniq.to_sentence
        lessons.one? ? "The lesson on #{days} is a late cancellation#{then_what}" : "The lessons on #{days} are late cancellations#{then_what}"
      end

      # A coach's holiday for a student that waived the late cancellations (StudentHolidays::Set.waive_all).
      def waived_line
        return unless @data["waived"] && Array(@data["lessons"]).any? { _1["charged"] }

        "Each lesson cancelled late comes back as credit for booked or new lessons with #{Copy.first_name(@data['set_by_name'] || @data['changed_by_name'])}."
      end

      def dates(key) = Array(@data[key]).map { Date.iso8601(_1) }

      # Families.

      def parent_joined
        parent = Copy.first_name(@data.fetch("parent_name"))
        child = Family.first_name(@data.fetch("learner_name"), user)
        [ "#{parent} joined as #{child}'s parent", "#{parent} can now see, move and cancel #{child}'s lessons.", "/my/account/children" ]
      end

      def parent_removed
        [ "Removed as a parent", "#{Copy.first_name(@data.fetch('parent_name'))} removed you as a parent of " \
                                 "#{Family.first_name(@data.fetch('learner_name'), user)}. Lessons and class places you booked stay yours.", "/my/home" ]
      end

      # Reviews (slice 11, piece 4): the coach told of a new review, "Lisa rated you 5 stars.", from the
      # notice's data, so it says what happened even after the review is changed or deleted. It opens the
      # coach's Reviews screen (piece 6b); an app older than that opens Home for an address it doesn't know.
      def review_left
        writer = @data["author_name"] ? Copy.first_name(@data["author_name"]) : Reviews::Shown::ANONYMOUS
        [ "New review", "#{writer} rated you #{Reviews.stars(@data.fetch('stars'))}.", "/settings/reviews" ]
      end
    end
  end
end
