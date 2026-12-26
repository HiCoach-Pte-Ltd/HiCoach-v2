module Push
  class Words
    # Group classes: the coach told who joined or left and when a class can't go ahead; the family told a
    # class is cancelled, what a place cancelled late costs, weather, a waiting list that ended, and a paid
    # month that is ending. The words are the class page's (GroupClasses::Page, Details, LateCancel,
    # WeatherStop) where it has them.
    module Classes
      private

      def class_title = @data.fetch("title")
      def class_starts = Time.zone.parse(Array(@data.fetch("starts_at")).first)

      # "on Wed 16 Dec, 8:00 am", "on Wed 16 Dec and Wed 23 Dec", or "from Wed 16 Dec on" for every week.
      def class_dates
        starts = Array(@data.fetch("starts_at")).map { Time.zone.parse(_1) }
        if @data["every_week"] then "from #{Copy.day(starts.first)} on"
        elsif starts.one? then "on #{Copy.day_time(starts.first)}"
        else "on #{starts.map { Copy.day(_1) }.uniq.to_sentence}"
        end
      end

      # A locked phone shows little more than the title, so it says which day is off: "Class on Wed 16 Dec is cancelled".
      def class_off_title
        starts = Array(@data.fetch("starts_at")).map { Time.zone.parse(_1) }
        if @data["every_week"] then "Class cancelled from #{Copy.day(starts.first)}"
        elsif starts.one? then "Class on #{Copy.day(starts.first)} is cancelled"
        else "Classes cancelled"
        end
      end

      # The coach's: "Chloe joined Saturday beginners on Sat 19 Dec, 9:00 am. 3 of 4 places taken.", or for a
      # weekly class "Chloe joined Saturday beginners every week from Sat 19 Dec, 9:00 am. ..."
      def class_joined
        names = Array(@data.fetch("learner_names")).map { Copy.first_name(_1) }.to_sentence
        how = if @data["waiting_list"] then "got a place in #{class_title} on #{Copy.day_time(class_starts)} from the waiting list"
        elsif @data["pays_monthly"] then "joined #{class_title}, paying monthly, from #{Copy.day(class_starts)}"
        elsif @data["every_week"] then "joined #{class_title} every week from #{Copy.day_time(class_starts)}"
        else "joined #{class_title} on #{Copy.day_time(class_starts)}"
        end
        [ "Class joined", "#{names} #{how}. #{places_taken}",
          "/classes/#{@data.fetch('group_class_id')}" ]
      end

      # "3 of 4 places taken."
      def places_taken = "#{@data.fetch('joined')} of #{@data.fetch('capacity')} places taken."

      # The class page's "Someone booked this time with Daniel before anyone joined the class.", for the coach.
      def class_taken
        [ "Class closed", "Someone booked #{Copy.day_time(class_starts)} with you before anyone joined #{class_title}, so the class is closed.",
          "/classes/#{@data.fetch('group_class_id')}" ]
      end

      # A place given up, with what a late one costs (LateCancel's "Chloe cancelled late, and Lisa pays
      # S$50."), which the coach is then asked about on the class's screen, and how full the class now is (spec:
      # "The coach is told who left and how full the class now is"), unless the place is kept until a later day.
      # The student who started the class takes everyone's place with theirs (for_everyone), so the coach is told
      # there is no class.
      def class_left
        return started_class_cancelled if @data["for_everyone"]

        name = Copy.first_name(@data.fetch("learner_name"))
        line =
          if @data["account_switched_off"]
            "HiCoach cancelled #{name}'s place in #{class_title} on #{Copy.day_time(class_starts)}. Nothing is charged."
          elsif @data["last_day"]
            "#{name} has cancelled the entire series of #{class_title}. #{name}'s place is kept until #{Copy.day(on('last_day'))}, which is paid for."
          elsif @data["every_week"] then "#{name}'s place in #{class_title} is cancelled from #{Copy.day(class_starts)} on."
          else "#{name}'s place in #{class_title} on #{Copy.day_time(class_starts)} is cancelled."
          end
        line += " #{left_late(name)}" if @data["late_charge_cents"]
        line += " #{places_taken}" if @data["joined"] && !@data["last_day"]
        [ "Class place cancelled", line, "/classes/#{@data.fetch('group_class_id')}" ]
      end

      # Another parent gave up places this parent pays for: "Tom cancelled Chloe's place in Saturday beginners on
      # Sat 19 Dec, 9:00 am. Nothing is charged." A late one has class_late_charge as well, which says what it costs.
      def class_left_by_parent
        parent = Copy.first_name(@data.fetch("parent_name"))
        child = Family.first_name(@data.fetch("learner_name"), user)
        everyone = " #{child} started the class, so it is cancelled for everyone." if @data["for_everyone"]
        nothing = " #{@data['checking'] ? CardPayment::STILL_CHECKING : 'Nothing is charged.'}" unless @data["charged"]
        [ "#{parent} cancelled #{child}'s class", "#{parent} cancelled #{child}'s place in #{class_title} #{class_dates}.#{everyone}#{nothing}", "/my/home" ]
      end

      # "Tennis group class on Fri 25 Dec, 9:00 am is cancelled for everyone. Mira, who started it, cancelled. Nobody is charged."
      def started_class_cancelled
        name = Copy.first_name(@data.fetch("learner_name"))
        what = @data["every_week"] ? "is cancelled for everyone from #{Copy.day(class_starts)} on" : "on #{Copy.day_time(class_starts)} is cancelled for everyone"
        why = if @data["account_switched_off"] then "HiCoach cancelled the place of #{name}, who started it. Nobody is charged."
        elsif @data["late_charge_cents"] then left_late("#{name}, who started it,", name)
        else "#{name}, who started it, cancelled. Nobody is charged."
        end
        [ class_off_title, "#{class_title} #{what}. #{why}",
          "/classes/#{@data.fetch('group_class_id')}" ]
      end

      # "Chloe cancelled late, and Lisa pays S$50."
      def left_late(who, name = who)
        payer_name = Copy.first_name(@data.fetch("payer_name"))
        "#{who} cancelled late#{payer_name == name ? ' and' : ", and #{payer_name}"} pays #{Copy.money(@data['late_charge_cents'])}."
      end

      # As the class's screen says it (GroupClasses::Details.too_few_line): "fewer than 3 students had joined
      # by 8 pm the night before. Nobody was charged."
      def class_too_few
        return unless group_class

        why = GroupClasses::Details.too_few(@data.fetch("min_students"), window: @data["check"] == "window")
        [ class_off_title, "#{class_title} on #{Copy.day_time(class_starts)} is cancelled: #{why}. Nobody was charged.",
          "/classes/#{group_class.id}" ]
      end

      # The class page's words for a cancelled class: the coach's reason, or why, and that nobody is charged. A parent
      # reads whose class it is: "Chloe's class, Saturday beginners, is cancelled on Sat 19 Dec, 9:00 am."
      def class_cancelled
        return unless group_class

        page = GroupClasses::Page.new(group_class, user, now: Time.current)
        why = @data["every_week"] ? page.cancelled_intro(all_over: nil) : page.intro if page.state == :cancelled
        [ class_off_title, [ "#{class_of_child} is cancelled #{class_dates}.", why ].compact.join(" "),
          "/my/classes/#{group_class.id}" ]
      end

      def class_of_child
        names = Array(@data["learner_names"])
        return class_title if names.all? { Family.own_name?(_1, user) }

        "#{names.map { named(_1) }.to_sentence.upcase_first} class, #{class_title},"
      end

      # The class page's late line: "... after free cancellation ended, so you pay S$50 for your place. If
      # the class still fills up, you pay nothing." Someone other than the payer gave it up (parent_name), or a holiday did.
      # In a class the student started (for_everyone) nobody can take it.
      def class_late_charge
        place = "#{named(@data.fetch('learner_name'))} place in #{class_title} on #{Copy.day_time(class_starts)}"
        what = @data["parent_name"] ? "#{Copy.first_name(@data['parent_name'])} cancelled #{place}" : "#{place.upcase_first} was cancelled"
        after = @data["for_everyone"] ? "The class is cancelled for everyone." : "If the class still fills up, you pay nothing."
        [ "Class place cancelled late",
          "#{what} after free cancellation ended, so you pay #{Copy.money(@data.fetch('amount_cents'))} for it. #{after}",
          "/my/classes/#{@data.fetch('group_class_id')}" ]
      end

      def class_place_taken
        who = @data["back_by"] ? "#{Copy.first_name(@data['back_by'])} took back" : "Someone else took"
        [ "Class place taken", "#{who} #{named(@data.fetch('learner_name'))} place in #{class_title} on " \
                               "#{Copy.day_time(class_starts)}, so you pay nothing for it.", "/my/home" ]
      end

      # WeatherStop.student_line: "Weather stopped the class at 9:20 am. 30 min counts as played, so you pay S$25."
      def class_weather_stopped
        place = GroupClassPlace.find_by(id: @data["place_id"]) or return
        line = GroupClasses::WeatherStop.student_line(place.group_class, [ place ], @notification.user) or return
        [ "Weather stopped #{named(place.learner.name)} class", "#{class_title} on #{Copy.day(class_starts)}: #{line}",
          "/my/classes/#{place.group_class_id}" ]
      end

      # Before the first hold after a month paid for a weekly class (GroupClasses::Subscriptions). The last
      # sentence is the class page's (GroupClasses::Page#payment_line).
      def class_month_ending
        name = @data.fetch("learner_name")
        stays = Family.own_name?(name, user) ? "You keep your place" : "#{Family.first_name(name, user)} keeps the place"
        held = @data["hold_on"] ? "on #{Copy.day(on('hold_on'))}" : "now"
        [ "You pay for each class from #{Copy.day(class_starts)}",
          "The month paid for doesn't cover #{class_title} on #{Copy.day_time(class_starts)}. #{stays}, and each class from then on is paid for " \
          "on its own. We hold #{Copy.money(@data.fetch('amount_cents'))} on your card #{held}. When the class ends you pay the price for the " \
          "number of students in it, and the rest goes back to your card.",
          "/my/classes/#{@data.fetch('group_class_id')}" ]
      end

      # "S$36 of what you paid for Chloe's place in Saturday beginners in December couldn't be sent back to your card.", in
      # the class page's words (ClassMonth#back_words). It opens the last class of the month whose money came back: the
      # coach cancelled it or didn't come, or HiCoach decided so.
      def month_not_sent(refund)
        month = refund.class_month
        cents = Copy.money(refund.amount_cents)
        paid = refund.amount_cents < month.amount_cents ? "#{cents} of what you paid" : "The #{cents} you paid"
        back = month.shares.includes(:group_class, group_class_place: :disagreement)
                    .select { _1.status == "back" || _1.group_class_place&.disagreement&.refunded? }.map(&:group_class).max_by(&:starts_at)
        [ "#{paid} for #{named(month.learner.name)} place in #{month.group_class_series.shown_title} in #{month.name} #{month.back_words}.",
          back ? "/my/classes/#{back.id}" : "/my/home" ]
      end

      # "You and Chloe didn't get a place in Clinic on Wed 16 Dec, 8:00 am." (GroupClasses::WaitedInVain).
      def class_wait_passed
        whose = Array(@data["learner_names"]).map { Family.own_name?(_1, user) ? "You" : Family.first_name(_1, user) }.to_sentence
        later = " We'll tell you if a place for every week comes free." if @data["every_week"]
        [ "No place in the class", "#{whose} didn't get a place in #{class_title} on #{Copy.day_time(class_starts)}.#{later}", "/my/home" ]
      end

      def class_wait_ended
        dates = " on #{Copy.day_time(class_starts)}" unless @data["every_week"]
        names = Array(@data["learner_names"])
        whose = " for #{names.map { Family.own_name?(_1, user) ? 'you' : Family.first_name(_1, user) }.to_sentence}" unless names.all? { Family.own_name?(_1, user) }
        [ "Waiting list closed", "#{class_title}#{dates} is cancelled, so its waiting list has ended#{whose}.", "/my/home" ]
      end
    end
  end
end
