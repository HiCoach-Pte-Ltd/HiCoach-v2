module Student
  # "Holidays", hicoach.app/account/holidays (spec, "Student holidays", 9 Dec 2026): the holidays
  # set for the login and their children that haven't ended, and the form that adds one: the first
  # and last day away, and who is away. The form opens the review (HolidayReview) before anything
  # is set. Every sentence is written here; the view shows it as given.
  class HolidaysPage
    PATH = "/account/holidays".freeze
    REVIEW_PATH = "#{PATH}/review".freeze

    # Someone the login can set a holiday for: "Me", or a child's name.
    Person = Data.define(:id, :name, :ticked)
    # A holiday set: its dates, who is away, and who set it when it wasn't the login. Every one can
    # be removed or changed, also one a coach set (Joshua, 9 Dec 2026): remove_path, and change_path
    # with the first and last day as the form shows them; first_day_stays for a holiday that has
    # started.
    Row = Data.define(:id, :dates, :who, :set_by_line, :remove_path, :change_path, :starts_on, :ends_on, :first_day_stays)

    # ticked: the ids ticked on a form that was refused; nil ticks everyone.
    def initialize(user, now:, ticked: nil)
      @user = user
      @now = now
      @ticked = ticked
    end

    def intro
      "Tell your coaches when you're away. Lessons in those dates are cancelled, no weekly lessons are made in them, " \
        "and your weekly lessons carry on afterwards."
    end

    def people
      @people ||= StudentHolidays.people(@user).map do |learner|
        Person.new(id: learner.id, name: learner.user_id == @user.id ? "Me" : learner.name,
                   ticked: @ticked.nil? || @ticked.include?(learner.id))
      end
    end

    # With one person there is nobody to choose between.
    def ask_who? = people.size > 1

    # For a login with no lessons of its own and no child.
    def nobody_line = "A holiday is for lessons you have booked. Book a lesson first."

    def rows
      @rows ||= StudentHolidays.upcoming(@user, now: @now).map do |holiday|
        Row.new(id: holiday.id, dates: self.class.dates(holiday.starts_on, holiday.ends_on), who: who(holiday.learner), set_by_line: set_by_line(holiday),
                remove_path: "#{PATH}/#{holiday.id}/remove", change_path: "#{PATH}/#{holiday.id}/change",
                starts_on: holiday.starts_on.iso8601, ends_on: holiday.ends_on.iso8601,
                first_day_stays: holiday.starts_on < @now.in_time_zone.to_date)
      end
    end

    def change_label = "Change dates"
    def remove_label = "Remove holiday"

    def none_line = "No holidays set."
    def none_hint = "Away soon? Add the first and last day below, and you see what it changes before anything is set."

    # The page's labels.
    def title = "Holidays"
    def add_title = "Add a holiday"
    def first_day_label = "First day away"
    def last_day_label = "Last day away"
    def who_label = "Who is away?"
    def see_label = "See what it changes"

    # Which part of the form a refusal is about, so the page says it there: who is away, or the dates.
    def self.field(code) = code == "holiday_nobody" ? "who" : "dates"

    # The earliest day a holiday can start: today, Singapore time.
    def today = @now.in_time_zone.to_date.iso8601

    # "Sat 19 Dec – Sat 2 Jan"; one day: "Sat 19 Dec".
    def self.dates(starts_on, ends_on) = Coach::HolidayLines.range(starts_on, ends_on)

    # What the page says once the holiday is set.
    def self.set_notice(plan)
      coaches = plan.coaches.map { Copy.first_name(_1.user.name) }.uniq
      told = " #{coaches.to_sentence} #{coaches.one? ? 'has' : 'have'} been told." if coaches.any?
      "Your holiday, #{dates(plan.starts_on, plan.ends_on)}, is set.#{told}"
    end

    # What the page says once a holiday is removed or its dates are changed.
    def self.changed_notice(change)
      done = if change.after.nil? then "The holiday is removed."
      elsif change.removing? then "The holiday has ended."
      else "The holiday is now #{dates(*change.after)}."
      end
      lessons = change.back.size
      places = change.class_back.size
      parts = [ ("#{lessons} weekly #{'lesson'.pluralize(lessons)}" if lessons.positive?),
                ("#{places} class #{'place'.pluralize(places)}" if places.positive?) ].compact
      back = " #{parts.to_sentence} #{lessons + places == 1 ? 'is' : 'are'} back on." if parts.any?
      coaches = change.coaches.map { Copy.first_name(_1.user.name) }.uniq
      told = " #{coaches.to_sentence} #{coaches.one? ? 'has' : 'have'} been told." if coaches.any?
      "#{done}#{back}#{told}"
    end

    private

    def who(learner) = learner.user_id == @user.id ? "You" : learner.name

    def set_by_line(holiday)
      if holiday.set_by_coach? then "Set by #{holiday.coach_profile.user.name}, for lessons with #{Copy.first_name(holiday.coach_profile.user.name)} only."
      elsif holiday.set_by_id != @user.id then "Set by #{holiday.set_by.name}."
      end
    end
  end
end
