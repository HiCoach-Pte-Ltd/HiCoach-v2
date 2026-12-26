module Push
  class Words
    # A booked lesson changing: cancelled by the coach or the student, credit given back, weather, a coach
    # who didn't show up, a disagreement going on and being decided, HiCoach's staff changing it, and an
    # event put back in Google Calendar. The family's words are the lesson page's (Student::LessonPage).
    module Lessons
      private

      # The lesson page's line for a cancelled lesson: "Daniel cancelled this lesson on Sat 12 Dec. Nothing
      # is charged. Daniel's reason: Sick." Cancelling from a lesson on cancels the later ones too, and the weekly lessons
      # stop: said even when only one is on the calendar yet, or the family would wait for the next.
      def lesson_cancelled_by_coach
        return unless @lesson

        later = Array(@data["lessons"]).size - 1
        day = Copy.day(@lesson.starts_at)
        stopped = @data["scope"] == "all_later"
        title = if stopped then "#{whose.upcase_first} weekly lessons stop from #{day}"
        elsif later.positive? then "#{whose.upcase_first} lessons from #{day} are cancelled" # A weekly lesson link taken back.
        else "#{whose.upcase_first} lesson on #{day} is cancelled"
        end
        line = page_intro || "#{coach_first} cancelled #{whose} lesson on #{Copy.day_time(@lesson.starts_at)}. Nothing is charged."
        more = [ ("The #{later == 1 ? 'later lesson is' : "#{later} later lessons are"} cancelled too." if later.positive?),
                 (credit_gone(cancelled_together - [ @lesson ]) if later.positive?),
                 *(cancelled_together - [ @lesson ]).select(&:old_app_money_back?)
                                                    .map { Copy.old_app_money_back("#{whose.upcase_first} lesson on #{Copy.day(_1.starts_at)}") },
                 ("The weekly lessons have stopped." if stopped),
                 Credits.moved_line(cancelled_together, user, now: Time.current) ].compact
        # The coach's reason ends the line without a full stop.
        line = "#{line}." if more.any? && !line.end_with?(".")
        line = [ line, *more ].join(" ")
        [ title, line, "/my/lessons/#{@lesson.id}" ]
      end

      # The lesson, with the later ones the coach cancelled in the same press.
      def cancelled_together
        return [] unless @lesson.cancellation

        Lesson.joins(:cancellation).where(payer: @lesson.payer, coach_profile: @lesson.coach_profile,
                                          cancellations: { cancelled_at: @lesson.cancellation.cancelled_at }).order(:starts_at).to_a
      end

      # A lesson, or weekly lessons, cancelled because an account was switched off (SwitchedOff::Close).
      # Never pushed: only the list of notices shows it. Like SwitchedOff::LINE, it never says whose
      # account: "HiCoach cancelled the lesson with Marcus on Sat 19 Dec, 9:00 am. Nothing is charged."
      # line: what became of the payer's money that was taken early for a weekly lesson.
      def lesson_cancelled_account_off
        weekly = @data["weekly"] == true
        what = if coach? then "the #{weekly ? 'weekly lessons' : 'lesson'} with #{short(@data.fetch('learner_name'))}"
        else "#{whose} #{weekly ? 'weekly lessons' : 'lesson'} with #{Copy.first_name(@data.fetch('coach_name'))}"
        end
        starts = at("starts_at")
        when_line = weekly ? "from #{Copy.day(starts)}" : "on #{Copy.day_time(starts)}"
        address = if @lesson then lesson_screen
        else coach? ? "/schedule" : "/my/lessons"
        end
        body = "HiCoach cancelled #{what} #{when_line}. Nothing is charged."
        body = Payments::TakenEarly.in_place(body, @data["line"]) if @data["line"]
        off = weekly ? switched_off_with : [ @lesson ].compact
        off.each { body = Payments::TakenEarly.checked(body, _1) }
        gone = credit_gone(off) unless coach?
        [ weekly ? "Weekly lessons cancelled" : "Lesson cancelled", [ body, gone ].compact.join(" "), address ]
      end

      # The notices of a cancellation go to the one who pays.
      def credit_gone(lessons) = Credits.gone_line(lessons, now: Time.current)

      def switched_off_with
        series&.lessons.to_a.select { (coach? || _1.payer_id == user.id) && _1.cancellation&.reason == SwitchedOff::REASON }
      end

      # The coach's words for whose cancellation it is (Coach::LessonDetails): "Counts as Lisa's late
      # cancellation." or "Lisa isn't charged."
      def lesson_cancelled_by_student
        return unless @lesson

        who = Copy.first_name((@lesson.cancellation&.cancelled_by || @lesson.payer).name)
        child = Copy.first_name(learner.name)
        whose_lesson = child == who ? "the" : "#{child}'s"
        all_later = @data["scope"] == "all_later"
        what = all_later ? "#{whose_lesson} weekly lessons from #{Copy.day(@lesson.starts_at)} on" : "#{whose_lesson} lesson on #{Copy.day_time(@lesson.starts_at)}"
        money = if all_later then all_later_money
        elsif Array(@data["lessons"]).any? { _1["charged"] } then late_and_paid([ @lesson ])
        elsif @lesson.old_app_money_back? then Copy.old_app_money_back_to(payer)
        elsif Payments::TakenEarly.unsure?(@lesson) then CardPayment::STILL_CHECKING
        else "#{payer} isn't charged."
        end
        [ all_later ? "Lessons cancelled" : "Lesson cancelled", "#{who} cancelled #{what}. #{money}", "/lessons/#{@lesson.id}" ]
      end

      # For weekly lessons cancelled from one on: some may have been paid for in the old app, and some not.
      def all_later_money
        lessons = Array(@data["lessons"])
        charged = lessons.count { _1["charged"] }
        back = cancelled_together.select(&:old_app_money_back?)
        others = lessons.size - charged - back.size
        [ (late_and_paid(cancelled_together.select { _1.cancellation.charged? }) if charged.positive?),
          (Copy.old_app_money_back_for(payer, back) if back.any?),
          (not_charged_words(back, others) if charged.zero? && others.positive?) ].compact.join(" ")
      end

      def not_charged_words(back, others)
        return CardPayment::STILL_CHECKING if cancelled_together.any? { Payments::TakenEarly.unsure?(_1) }

        back.any? ? "#{Copy.others_not_charged(payer, others)}." : "#{payer} isn't charged."
      end

      # "Counts as Lisa's late cancellation. You're paid for it once Lisa's payment goes through.": what it means for
      # the coach. Package credit has paid them by now ("You earned S$95.45 for it."); the card is charged in the next
      # minutes, and can still say no. Nothing more for credit that adds nothing to the wallet: paid upfront, given
      # back for an earlier lesson, or moved from the old app.
      def late_and_paid(lessons)
        earned = CoachEarning.where(lesson_id: lessons.map(&:id)).sum(:amount_cents)
        card = Payments.on? && lessons.any? { ::Lessons::Payment.new(_1, now: Time.current).card_cents.positive? }
        it = lessons.one? ? "it" : "them"
        once = "once #{payer}'s payment goes through"
        paid = if earned.positive? then "You earned #{Copy.money(earned)} for #{it}#{", and the rest comes #{once}" if card}."
        elsif card then "You're paid for #{it} #{once}."
        end
        [ "Counts as #{payer}'s late cancellation.", paid ].compact.join(" ")
      end

      # Told to the one who cancelled a weekly lesson from a lesson on, as the cancel page says it.
      def series_cancelled_by_student
        return unless @lesson

        [ "Weekly lessons cancelled", "#{whose.upcase_first} weekly lessons with #{coach_first} stop from #{Copy.day(@lesson.starts_at)}.",
          "/my/lessons" ]
      end

      # The coach gave credit back (Waivers::Set): on a late cancellation, on a weather report, or on a
      # lesson that was taught. It may go at once to a lesson already booked (Credits::TopUp), so it isn't said to be
      # left to book with.
      def cancellation_waived = given_back("Late cancellation waived")
      def weather_waived = given_back("Credit given back")
      def lesson_credit_given = given_back("Credit given back")

      def given_back(title)
        return unless @lesson

        minutes, previous = @data.values_at("minutes", "previous_minutes").map(&:to_i)
        lesson = "#{whose} lesson on #{Copy.day(@lesson.starts_at)}"
        if minutes.zero?
          [ "Credit taken back", "#{coach_first} took back the credit given back for #{lesson}.", lesson_screen ]
        elsif previous.positive?
          [ "Credit changed", "#{coach_first} changed the credit given back for #{lesson} to #{Copy.credits(minutes)}.", lesson_screen ]
        else
          [ title, "#{Copy.credits(minutes).upcase_first} comes back for #{lesson}. It pays for booked or new lessons with #{coach_first}.", lesson_screen ]
        end
      end

      # The coach reported that weather stopped play: the lesson page's "Weather stopped play at 9:20 am: 30
      # min played. S$80 is charged to your card when the lesson ends. 30 min of credit comes back for booked or new lessons with Daniel."
      def weather_reported
        report = @lesson&.weather_report or return
        waiting = Credits::AfterPayment.waiting_minutes(@lesson, now: Time.current)
        back = report.rules_credit_back_minutes - waiting
        [ "Weather stopped play",
          [ "#{coach_first} reported that weather stopped play at #{Copy.time(report.stopped_at)} in #{whose} lesson on " \
            "#{Copy.day(@lesson.starts_at)}#{Weather.played_words(report.played_minutes, report.unplayed_minutes)}",
            Student::LessonPage.new(@lesson, user, now: Time.current).stopped_charge,
            ("#{Copy.credits(back).upcase_first} comes back for booked or new lessons with #{coach_first}." if back.positive?),
            ("#{Copy.credits(waiting).upcase_first} comes#{' too' if back.positive?}#{Credits::AfterPayment.once_paid(@lesson, now: Time.current)}." if waiting.positive?) ].compact.join(" "),
          "/my/lessons/#{@lesson.id}" ]
      end

      # The coach's answer to the family's weather report, and what it means, as the lesson page then says.
      def weather_report_accepted
        return unless @lesson

        lesson = "#{whose} lesson on #{Copy.day(@lesson.starts_at)}"
        said = if @data["answered"] then "#{coach_first} agreed to the weather report for #{lesson}."
        else "#{coach_first} didn't answer the weather report for #{lesson} in time, so it is accepted."
        end
        page = Student::LessonPage.new(@lesson, user, now: Time.current)
        [ "Weather report accepted", [ said, page.weather_line(charge: true) || page.intro ].compact.join(" "), "/my/lessons/#{@lesson.id}" ]
      end

      def weather_report_declined
        return class_weather_report_declined unless @lesson

        outcome = Student::LessonPage.new(@lesson, user, now: Time.current).declined_outcome
        later = " #{Disagreements::Page.later_line}" unless Time.current < @lesson.starts_at
        [ "Weather report not accepted", "#{coach_first} said no to the weather report for #{whose} lesson on #{Copy.day(@lesson.starts_at)}, " \
                                         "so #{outcome}.#{later}", "/my/lessons/#{@lesson.id}" ]
      end

      # The same in a group class. A yes is told to everybody in it, as the class's own notice (Weather::AnswerStudentReport).
      def class_weather_report_declined
        report = class_place&.student_weather_report or return
        outcome = GroupClasses::StudentWeatherWords.new(report, now: Time.current).declined_outcome
        wrong = " #{GroupClasses::NoShowWords.wrong_line}" unless Time.current < class_starts
        [ "Weather report not accepted", "#{coach_first} said no to the weather report for #{class_title} on #{Copy.day(class_starts)}, " \
                                         "so #{outcome}.#{wrong}", class_screen ]
      end

      # A report that the coach didn't show up.

      def no_show_withdrawn
        return unless @lesson || class_place

        [ "No-show report taken back", "#{no_show_by} took back the report that you didn't show up for #{no_show_of}. " \
                                       "The #{@lesson ? 'lesson' : 'place'} stays as booked.", @lesson ? lesson_screen : class_screen ]
      end

      # Who reported it.
      def no_show_by
        about = @lesson || class_place
        Copy.first_name((about.no_show_report&.reported_by || about.payer).name)
      end

      # The family's: the lesson page's "This lesson was cancelled because Daniel didn't show up. Nothing is
      # charged. 1 credit refunded, 4 left." The coach is told only when they didn't answer, as the Requests list warned.
      def no_show_accepted
        return class_no_show_accepted unless @lesson

        late = "#{coach_first} didn't answer in time. " unless @data["answered"]
        unless coach?
          money = Student::LessonPage.new(@lesson, user, now: Time.current).no_show_money
          return [ "No-show report accepted", "#{late}#{whose.upcase_first} lesson on #{Copy.day_time(@lesson.starts_at)} was cancelled " \
                                              "because #{coach_first} didn't show up. #{money}".strip, "/my/lessons/#{@lesson.id}" ]
        end

        paid = Coach::LessonDetailLines.no_show_unpaid(@lesson, on: @lesson.cancellation&.cancelled_at || Time.current)
        [ "No-show report accepted", "You didn't answer #{no_show_by}'s report in time, so #{childs_lesson} on #{Copy.day_time(@lesson.starts_at)} " \
                                     "is cancelled#{paid}. #{Disagreements::Page.later_line}", "/lessons/#{@lesson.id}" ]
      end

      # The lesson page's "Daniel says the lesson went ahead, so it is charged in full."
      def no_show_declined
        return class_no_show_declined unless @lesson

        charge = ", so #{Copy.full_charge(@lesson, now: Time.current)}" unless Cancellations::Rules.free?(@lesson)
        [ "No-show report declined", "#{coach_first} says #{whose} lesson on #{Copy.day_time(@lesson.starts_at)} went ahead#{charge}. " \
                                     "#{Disagreements::Page.later_line}",
          "/my/lessons/#{@lesson.id}" ]
      end

      # The same for a place in a group class: the class's screen has the same words (GroupClasses::NoShowWords).
      def class_no_show_accepted
        return unless class_place

        words = GroupClasses::NoShowWords.about(class_place)
        title = "No-show report accepted"
        if coach?
          said = "You didn't answer #{no_show_by}'s report in time, so #{words.unpaid_line("#{class_title} on #{Copy.day_time(class_starts)}")}. " \
                 "#{Disagreements::Page.later_line("class")}"
        else
          # Someone who reported nothing isn't told of a report.
          reported = class_place.no_show_report&.accepted?
          title = "#{coach_first} didn't show up" unless reported
          late = "#{coach_first} didn't answer in time. " if reported && !@data["answered"]
          said = "#{late}#{coach_first} didn't show up for #{class_title} on #{Copy.day_time(class_starts)}, so #{words.nothing_charged(user)}."
        end
        [ title, said, class_screen ]
      end

      def class_no_show_declined
        report = class_place&.no_show_report or return
        [ "No-show report declined", "#{coach_first} says #{class_title} on #{Copy.day_time(class_starts)} went ahead" \
                                     "#{GroupClasses::NoShowWords.new(report).after_no(user)}. " \
                                     "#{Disagreements::Page.later_line("class")}", class_screen ]
      end

      # A disagreement going on, told to the other side (Disagreements::Page has the words).

      # The class ones (a student's place, GroupClasses.place_data) open the class's screen, which has it.
      def class_disagreed(by)
        return unless class_place

        asked = coach? && Disagreement.for_coach_to_answer.exists?(group_class_place_id: class_place.id)
        [ "Disagreement", "#{by} disagrees about #{disagreed_about(by: @data.fetch('by'))}. Send your side, then HiCoach decides.", asked ? REQUESTS : class_screen ]
      end

      def lesson_disagreement_answered
        return unless @lesson || class_place

        [ "Disagreement", "#{Copy.first_name(@data.fetch('by'))} sent their side about #{disagreed_about(by: @data.fetch('by'))}. " \
                          "HiCoach has both sides and decides next.", disagreement_screen ]
      end

      def lesson_disagreement_files_added
        return unless @lesson || class_place

        [ "Disagreement", "#{Copy.first_name(@data.fetch('by'))} added photos or PDFs about #{disagreed_about(by: @data.fetch('by'))}.",
          disagreement_screen ]
      end

      # Each side's decided line: "HiCoach looked into it. S$80 goes back to your card. ..."
      def lesson_disagreement_decided
        about = @lesson || class_place
        return unless about&.disagreement&.decided?

        page = Disagreements::Page.for(about, side: coach? ? "coach" : "student", viewer: user, now: Time.current)
        [ about.disagreement.hicoach_pays? ? page.title : "Disagreement decided", "#{disagreed_about.upcase_first}: #{page.line}", disagreement_screen ]
      end

      # A refund that failed: of a lesson or a place in a class HiCoach decided about, or of a month of a weekly class
      # (Classes) or a package (Money).
      # Whoever paid has nothing to do then, and reads so (staff find it on Disagreements). Not where the line says already
      # what comes of the money: the bank has it, or HiCoach checks first.
      def refund_failed
        title, said, screen = refund_not_sent
        [ title, (said.include?("couldn't be sent back") ? "#{said} HiCoach sorts that out." : said), screen ] if said
      end

      def refund_not_sent
        about = @lesson || class_place
        return decided_refund_failed(about) if about

        refund = CardRefund.find_by(id: @data["refund_id"]) or return
        [ "Refund didn't go through", *(refund.class_month ? month_not_sent(refund) : package_not_sent(refund)) ]
      end

      # The refund a decided notice promised failed: the page's "S$80 couldn't be sent back to your card."
      def decided_refund_failed(about)
        return unless about.disagreement&.decided?

        said = Disagreements::Page.for(about, side: "student", viewer: user, now: Time.current).refund_failed_line or return
        held = CardRefund.find_by(id: @data["refund_id"])&.waits_for_bank?
        [ held ? "Refund waits for your bank" : "Refund didn't go through", "#{disagreed_about.upcase_first}: #{said}", disagreement_screen ]
      end

      # Staff's next try for it went through (Payments::SendRefund.tell_sent).
      def refund_sent
        shows = "It can take a few days to show."
        if @lesson || class_place
          return [ "Refund sent", "#{disagreed_about.upcase_first}: #{Copy.money(@data.fetch('amount_cents'))} was sent back to your #{refund_goes_to} " \
                                  "after all. #{shows}", disagreement_screen ]
        end

        bought = CardRefund.find_by(id: @data["refund_id"])&.package_purchase or return
        [ "Refund sent", "#{package_refund(bought, @data.fetch('amount_cents'))} was sent back to the #{package_paid_from(bought)} after all. #{shows}", "/my/packages" ]
      end

      # refund_failed for the coach: what HiCoach decided is off their wallet already.
      def student_refund_failed
        about = @lesson || class_place or return
        [ "Refund didn't go through", "#{disagreed_about.upcase_first}: #{Copy.money(@data.fetch('amount_cents'))} couldn't be sent back to " \
                                      "#{Copy.first_name(about.payer.name)}'s #{refund_goes_to} yet. HiCoach sorts that out. Nothing more comes off your wallet for it.", disagreement_screen ]
      end

      def refund_goes_to = CardRefund.find_by(id: @data["refund_id"])&.goes_to || "card"

      def disagreement_screen
        return class_screen unless @lesson

        coach? ? "/lessons/#{@lesson.id}" : "/my/lessons/#{@lesson.id}/disagreement"
      end

      # "Chloe's lesson on Sat 12 Dec, 11:00 am", or "your place in Beginners' clinic on Wed 16 Dec, 8:00 am". The class
      # alone when it is their own place: by, whom the sentence names already.
      def disagreed_about(by: nil)
        return "#{lesson_ref} on #{Copy.day_time(@lesson.starts_at)}" if @lesson

        "#{"#{named(@data.fetch('learner_name'))} place in " unless by == @data.fetch('learner_name')}#{class_title} on #{Copy.day_time(class_starts)}"
      end

      # HiCoach's staff moved a lesson, changed its length or its place (Admin::ChangeLesson), for both sides.
      def lesson_changed_by_hicoach
        return unless @lesson

        was, starts, ends = at("was_starts_at"), at("starts_at"), at("ends_at")
        now = [ ("on #{Copy.day_time(starts)}" if starts != was),
                ("#{Copy.duration(((ends - starts) / 60).round)} long" if ends - starts != at("was_ends_at") - was),
                ("at #{changed_place}" if changed_place != changed_place("was_")) ].compact
        skipped = Array(@data["skipped_dates"]).map { Copy.day(Date.iso8601(_1)) }
        them = @data["scope"] == "all_later" ? "them" : "it"
        closed = @data["closed_requests"].to_i
        line = [ "HiCoach changed #{lesson_ref} on #{Copy.day_time(was)}#{": it is now #{now.to_sentence}" if now.any?}.",
                 (new_cost if ends - starts != at("was_ends_at") - was),
                 ("The later lessons change with it." if @data["scope"] == "all_later"),
                 new_distance_charge,
                 ("Skipped: #{skipped.join(', ')}." if skipped.any?),
                 ("The request#{'s' if closed > 1} to move #{them} #{closed > 1 ? 'are' : 'is'} closed." if closed.positive?) ].compact.join(" ")
        [ "Lesson on #{Copy.day(was)} changed", line, lesson_screen ]
      end

      # Another length costs something else: whoever pays reads how, of this lesson. "S$160 is charged to your card when it ends."
      def new_cost
        ::Lessons::Payment.paid_with_line([ @lesson ], now: Time.current) if @lesson.payer_id == user.id && @lesson.status == "confirmed"
      end

      # For whoever pays: "The distance charge is now S$30. It was S$10."
      def new_distance_charge
        old_cents, new_cents = @data.values_at("was_surcharge_cents", "surcharge_cents")
        return if new_cents.nil? || @lesson.payer_id != user.id

        later = " for the later lessons" if @data["surcharge_later_only"]
        each = " a lesson" if @data["scope"] == "all_later"
        [ new_cents.zero? ? "There is no distance charge#{later} now." : "The distance charge#{later} is now #{Copy.money(new_cents)}#{each}.",
          ("It was #{Copy.money(old_cents)}." if old_cents.positive?) ].compact.join(" ")
      end

      # The coach set, changed or took away the place of a booked lesson, or its court or meeting point.
      def lesson_place_changed
        return unless @lesson

        coach = Copy.first_name(@data.fetch("coach_name"))
        count = @data["lessons"].to_i
        which = "#{whose} lesson on #{Copy.day_time(at('starts_at'))}#{later_lessons(count)}"
        line = if changed_place.nil? then "#{coach} removed the place from #{which}. Message #{coach} to agree where to meet."
        else
          "#{coach} #{@data['was_location_name'] ? 'changed' : 'set'} the place of #{which}: #{count > 1 ? 'they are' : 'it is'} now at #{changed_place}."
        end
        [ "Place changed #{count > 1 ? 'from' : 'for'} #{Copy.day(at('starts_at'))}", line, "/my/lessons/#{@lesson.id}" ]
      end

      # " and 2 later lessons", for a notice about more than one; else nil.
      def later_lessons(count) = (" and #{count - 1} later #{count == 2 ? 'lesson' : 'lessons'}" if count > 1)

      # The place in the notices above, before (prefix "was_") or now, with its court or meeting point only for those
      # who read it on the lesson's page: the coach, and the parents and student it is for.
      def changed_place(prefix = nil)
        detail = @data["#{prefix}location_detail"] if coach? || Family.member?(user, @lesson)
        Places.words(@data["#{prefix}location_name"], detail)
      end

      # A lesson or class moved or deleted in Google Calendar, or in an iPhone's (data "calendar"
      # "iphone"), put back: GoogleCalendar::WriteLessons's line. Older notices have no "calendar":
      # they are Google's.
      def calendar_event_restored
        address = if @data["record_type"] == "GroupClass" then (class_screen if group_class)
        elsif @lesson then lesson_screen
        end
        return unless address

        [ "Back in your #{@data['calendar'] == 'iphone' ? 'Apple' : 'Google'} Calendar", @data.fetch("line"), address ]
      end

      # The lesson page's sentence under the title, naming the lesson: "Daniel cancelled Chloe's lesson on
      # Sat 19 Dec, 9:00 am. Nothing is charged."
      def page_intro
        return unless @lesson.status == "cancelled"

        Student::LessonPage.new(@lesson, user, now: Time.current, named: "#{whose} lesson on #{Copy.day_time(@lesson.starts_at)}").intro
      end
    end
  end
end
