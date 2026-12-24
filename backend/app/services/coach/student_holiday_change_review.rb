module Coach
  # The coach's review before removing a holiday they set for one student, or changing its dates
  # (spec, "A coach's holiday for one student", Joshua, 9 Dec 2026): what comes back, what stays
  # and why, and what the days added cancel (StudentHolidays::Change), in the coach's words.
  # Every sentence is written here; the app shows it as given.
  class StudentHolidayChangeReview < ::Student::HolidayChangeReview
    def initialize(change, now:)
      super(change, change.holiday.coach_profile.user, now: now)
    end

    def nothing_line
      "Nothing changes for #{Copy.first_name(@learner.name)}'s lessons with you." if lines.empty? && rejoins.empty?
    end

    # "Chloe's place in Juniors on Sat 19 Dec, 9:00 am stays given up."
    def rejoin_lines
      @change.places_to_rejoin.map do |place|
        "#{whose(place.learner).upcase_first} place in #{place.group_class.shown_title} on #{Copy.day_time(place.group_class.starts_at)} stays given up."
      end
    end

    def waive
      return unless @change.charges?

      StudentHolidayReview.waive(added_reviews.flat_map(&:charged_payers).uniq)
    end

    def told_line = StudentHolidayReview.told_line(@change.told_by_coach)

    def as_json(*)
      { id: @change.holiday.id, title: title, intro_lines: intro_lines, warning: warning, lines: lines.map(&:to_h),
        rejoin_lines: rejoin_lines, nothing_line: nothing_line, resume_lines: resume_lines, waive: waive, told_line: told_line,
        button: button, keep_label: keep_label, starts_on: starts_on, ends_on: ends_on,
        seen_starts_on: was[0], seen_ends_on: was[1] }
    end

    # "Chloe's holiday, Sat 19 Dec – Sat 9 Jan, is set. Lisa and Tom have been told."
    def self.set_notice(plan)
      learner = plan.learners.first
      Copy.sentences("#{Copy.first_name(learner.name)}'s holiday, #{::Student::HolidaysPage.dates(plan.starts_on, plan.ends_on)}, is set."         "#{have_been_told(StudentHolidays::Set.told_by_coach(plan))}")
    end

    # What the app says once the coach removes the holiday or changes its dates.
    def self.changed_notice(change)
      done = if change.after.nil? then "The holiday is removed."
      elsif change.removing? then "The holiday has ended."
      else "The holiday is now #{::Student::HolidaysPage.dates(*change.after)}."
      end
      back = change.back.size + change.class_back.size
      back_line = " #{back} #{back == 1 ? 'lesson is' : 'lessons are'} back on." if back.positive?
      Copy.sentences("#{done}#{back_line}#{have_been_told(change.told_by_coach)}")
    end

    def self.have_been_told(people)
      names = StudentHolidayReview.told_names(people)
      " #{names.to_sentence} #{names.one? ? 'has' : 'have'} been told." if names.any?
    end

    private

    def added_reviews
      @added_reviews ||= @change.added_plans.map { StudentHolidayReview.new(_1, now: @now) }
    end

    def title_for(starts_at, _coach, _learner) = Copy.day_time(starts_at)

    def why_text(why) = why == "one_off" ? "only weekly lessons come back." : super

    def why_line(why, coach, learner)
      case why
      when "taken" then "you have given this time to someone else."
      when "coach_away" then "you are away then."
      else super
      end
    end
  end
end
