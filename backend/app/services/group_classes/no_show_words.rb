module GroupClasses
  # What is said about a report that the coach didn't show up for a class (NoShows), to the coach and to the student
  # or parent: a lesson's own sentences (Coach::LessonDetailLines, Student::LessonPage). One student's report is
  # enough: once it is accepted nobody pays for the class, though it isn't cancelled.
  class NoShowWords
    # For the coach, about a place nobody reported during the class, in place of a report's line:
    # "Lisa reported a problem with Chloe's place after the class." What they wrote is under it (Disagreements::ClassPage).
    def self.after_class_line(place)
      by, learner = place.disagreement.opened_by, place.learner
      "#{Copy.first_name(by.name)} reported a problem#{" with #{Copy.first_name(learner.name)}'s place" unless learner.user_id == by.id} after the class."
    end

    # For a place whose student reported nothing: another's report can decide for them too.
    def self.about(place) = new(place.no_show_report, place)

    def initialize(report, place = report.group_class_place)
      @report = report
      @place = place
      @class = @place.group_class
    end

    # --- For the coach ------------------------------------------------------------------------------

    # "Lisa reported at 9:12 am that you didn't show up. If you agree, nobody pays for this class. You get no penalty
    # point."
    def coach_line
      "#{reporter} reported at #{Copy.time(@report.reported_at)} that you didn't show up. If you agree, #{nobody_pays}. You get no penalty point."
    end

    # "Answer by midnight. If you don't, nobody pays for this class and you aren't paid for it."
    def answer_by_line = "Answer by #{@report.answer_by_words}. If you don't, #{unpaid_line}."

    # Once it is settled, on the class's screen: "You agreed that you didn't show up, so nobody pays for this class."
    # An adult's report about their own place names nobody twice. nil for one taken back.
    def settled_line
      for_whom = " for #{student}" unless @report.about_own_place?
      case @report.status
      when "accepted"
        said = @report.answered_by_id ? "You agreed that you didn't show up" : "You didn't answer #{reporter}'s report in time"
        "#{said}, so #{nobody_pays}."
      when "declined" then "#{reporter} reported that you didn't show up#{for_whom}. You said the class went ahead."
      # How that ended is said under it (Disagreements::ClassPage).
      when "overruled" then "#{reporter} reported that you didn't show up#{for_whom}."
      end
    end

    # What it costs the coach not to answer. "nobody pays for this class and you aren't paid for it", with the class's
    # name in place of "this class" in the notice that says so.
    def unpaid_line(which = "this class") = "#{nobody_pays(which)}#{" and you aren't paid for it" unless free?}"

    # --- For the student or a parent ----------------------------------------------------------------

    # How the report stands, for this login; nil for one taken back, and once HiCoach decided against how it was
    # answered: the disagreement says it (Disagreements::ClassPage). Once any student's is accepted, that is said.
    def student_line(user)
      return "#{coach} didn't show up#{" for #{child(user)}" unless own?(user)}, so #{nothing_charged(user)}." if @place.missed_by_coach?

      case @report&.status
      when "waiting"
        who = @report.reported_by_id == user.id ? "You" : reporter
        "#{who} reported that #{coach} didn't show up#{" for #{child(user)}" unless own?(user)}. #{coach} can answer until #{@report.answer_by_words}. " \
          "If #{coach} doesn't, #{@place.monthly || free? ? nothing_charged(user) : 'nobody pays for this class'}."
      when "declined"
        return if @place.disagreement&.refunded?

        "#{went_ahead_line(user)}#{" #{Disagreements::Page.later_line("class")}" if can_disagree_later?}"
      end
    end

    # "Daniel says the class went ahead, so your place is charged in full, unless another report is still open."
    def went_ahead_line(user) = "#{coach} says the class went ahead#{after_no(user)}."

    # ", so your place is charged in full, unless another report is still open", after the coach's no to one report: nobody is
    # charged while another student's waits, and a yes to it is for the whole class (D95). Said
    # whether or not another waits, so that nobody learns of it here.
    def after_no(user)
      after = if_went_ahead(user) or return
      ", so #{after}#{', unless another report is still open' if @class.settled_at.nil? && @class.joined > 1}"
    end

    # What that means for the place, or nil when the class is free. Weather may have stopped it too: then only the time
    # played is paid for (Price.due_cents).
    def if_went_ahead(user)
      return if free?

      return "nothing comes back for #{whose(user)} place" if @place.monthly

      "#{whose(user)} place is charged #{(@class.weather_played_minutes || @class.duration_minutes) < @class.duration_minutes ? 'for the time played' : 'in full'}"
    end

    # "nothing is charged for your place", or for one a paid month covers "the money for this class goes back to your
    # card" ("Tom's card" when the other parent paid the month).
    def nothing_charged(user)
      return "nothing is charged for #{whose(user)} place" unless @place.monthly

      payer = @place.month_payer
      "the money for this class goes back to #{payer.nil? || payer == user ? 'your' : "#{Copy.first_name(payer.name)}'s"} card"
    end

    # After the coach's no to a student's report of the weather: nobody disagrees about that in the app.
    def self.wrong_line = "If that's not right, write to #{Emails::HELP}."

    # "your", or "Chloe's".
    def whose(user) = own?(user) ? "your" : "#{child(user)}'s"

    private

    # Said while there is no "Report" button yet, as on a lesson's page.
    def can_disagree_later? = Time.current < @class.ends_at && @place.disagreement.nil?

    # As for a lesson (Cancellations::Rules.free?): a class that costs nothing.
    def free? = !@place.monthly && Price.final_cents(@class).zero?
    def own?(user) = @place.learner.user_id == user.id
    def student = Copy.first_name(@place.learner.name)
    def child(user) = Family.first_name(@place.learner.name, user)
    def reporter = Copy.first_name(@report.reported_by.name)
    def coach = Copy.first_name(@class.coach_profile.user.name)

    # With students in it who paid a month: "nobody pays for this class, what a month paid for it goes back to the card".
    def nobody_pays(which = "this class")
      return "nothing is charged for #{which}" if free?

      "nobody pays for #{which}#{', what a month paid for it goes back to the card' if month_paid?}"
    end

    # Of the places already read, where a screen has them (GroupClass#joined).
    def month_paid?
      shown = @class.shown_places
      shown.loaded? ? shown.any? { _1.status == "confirmed" && _1.monthly } : @class.places.confirmed.exists?(monthly: true)
    end
  end
end
