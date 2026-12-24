module GroupClasses
  # What is said about a report that the coach didn't show up for one student's place in a class (NoShows), to the
  # coach and to the student or parent: a lesson's own sentences (Coach::LessonDetailLines, Student::LessonPage),
  # about the place alone. A class isn't cancelled by a report, and the other students' places don't change.
  class NoShowWords
    # For the coach, about a place nobody reported during the class, in place of a report's line:
    # "Lisa reported a problem with Chloe's place after the class." What they wrote is under it (Disagreements::ClassPage).
    def self.after_class_line(place)
      by, learner = place.disagreement.opened_by, place.learner
      "#{Copy.first_name(by.name)} reported a problem#{" with #{Copy.first_name(learner.name)}'s place" unless learner.user_id == by.id} after the class."
    end

    def initialize(report)
      @report = report
      @place = report.group_class_place
      @class = @place.group_class
    end

    # --- For the coach ------------------------------------------------------------------------------

    # "Lisa reported at 9:12 am that you didn't show up. If you agree, Lisa isn't charged for Chloe's place. The other
    # students' places don't change. You get no penalty point."
    def coach_line
      others = " The other students' places don't change." if @class.joined > 1
      "#{reporter} reported at #{Copy.time(@report.reported_at)} that you didn't show up. If you agree, #{if_agreed}.#{others} You get no penalty point."
    end

    # "Answer by midnight. If you don't, you aren't paid for Chloe's place."
    def answer_by_line = "Answer by #{@report.answer_by_words}. If you don't, #{unanswered}."

    # Once it is settled, on the class's screen: "You agreed that you didn't show up for Chloe, so Lisa isn't charged."
    # An adult's report about their own place names nobody twice. nil for one taken back.
    def settled_line
      for_whom, about = [ " for #{student}", " about #{student}" ] unless @report.about_own_place?
      case @report.status
      when "accepted"
        said = @report.answered_by_id ? "You agreed that you didn't show up#{for_whom}" : "You didn't answer #{reporter}'s report#{about} in time"
        "#{said}, so #{free? ? "nothing is charged" : back_or_not_charged}."
      when "declined" then "#{reporter} reported that you didn't show up#{for_whom}. You said the class went ahead."
      # How that ended is said under it (Disagreements::ClassPage).
      when "overruled" then "#{reporter} reported that you didn't show up#{for_whom}."
      end
    end

    # What it costs the coach not to have answered, for the notice that says so.
    def unpaid_line = "#{free? ? 'nothing is charged' : "you aren't paid"} for #{student}'s place"

    # --- For the student or a parent ----------------------------------------------------------------

    # How the report stands, for this login; nil for one taken back, and once HiCoach decided against how it was
    # answered: the disagreement says it (Disagreements::ClassPage).
    def student_line(user)
      case @report.status
      when "waiting"
        who = @report.reported_by_id == user.id ? "You" : reporter
        "#{who} reported that #{coach} didn't show up#{" for #{student}" unless own?(user)}. #{coach} can answer until #{@report.answer_by_words}. " \
          "If #{coach} doesn't, #{nothing_charged(user)}."
      when "accepted" then "#{coach} didn't show up#{" for #{student}" unless own?(user)}, so #{nothing_charged(user)}."
      when "declined"
        return if @place.disagreement&.refunded?

        "#{went_ahead_line(user)}#{" #{Disagreements::Page.later_line("class")}" if can_disagree_later?}"
      end
    end

    # "Daniel says the class went ahead, so your place is charged in full."
    def went_ahead_line(user)
      after = if_went_ahead(user)
      "#{coach} says the class went ahead#{", so #{after}" if after}."
    end

    # What that means for the place, or nil when the class is free.
    def if_went_ahead(user)
      return if free?

      @place.monthly ? "nothing comes back for #{whose(user)} place" : "#{whose(user)} place is charged in full"
    end

    # "nothing is charged for your place", or for one a paid month covers "the money for this class goes back to your
    # card" ("Tom's card" when the other parent paid the month).
    def nothing_charged(user)
      return "nothing is charged for #{whose(user)} place" unless @place.monthly

      payer = @place.month_payer
      "the money for this class goes back to #{payer.nil? || payer == user ? 'your' : "#{Copy.first_name(payer.name)}'s"} card"
    end

    # "your", or "Chloe's".
    def whose(user) = own?(user) ? "your" : "#{student}'s"

    private

    # Said while there is no "Report" button yet, as on a lesson's page.
    def can_disagree_later? = Time.current < @class.ends_at && @place.disagreement.nil?

    # As for a lesson (Cancellations::Rules.free?): a class that costs nothing.
    def free? = !@place.monthly && Price.final_cents(@class).zero?
    def own?(user) = @place.learner.user_id == user.id
    def student = Copy.first_name(@place.learner.name)
    def reporter = Copy.first_name(@report.reported_by.name)
    def coach = Copy.first_name(@class.coach_profile.user.name)
    def payer = Copy.first_name((@place.month_payer if @place.monthly)&.name || @place.payer.name)

    def if_agreed
      return "nothing is charged" if free?
      return "the money for this class goes back to #{payer}'s card" if @place.monthly

      "#{payer} isn't charged for #{payer == student ? 'this class' : "#{student}'s place"}"
    end

    def unanswered
      return "nothing is charged for #{student}'s place" if free?
      return "the money for this class goes back to #{payer}'s card and you aren't paid for #{student}'s place" if @place.monthly

      "#{payer} isn't charged and you aren't paid for #{student}'s place"
    end

    def back_or_not_charged = @place.monthly ? "the money for this class goes back to #{payer}'s card" : "#{payer} isn't charged"
  end
end
