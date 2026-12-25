module Student
  # What else the student, or the parent's child, has on at the times being booked, said before they book. It stops
  # nothing (spec, "Student holidays" and "Parents and children"):
  #   "Chloe is away 14 to 15 Jan." (a holiday of their own, or one this coach set)
  #   "Chloe also has a lesson with Mia on Thu 14 Jan, 4:30 pm." (or a class, or a request another coach hasn't answered)
  # Only what the login already sees of a child they act for (Family), and never the other lesson's place or price.
  # shortcut: a weekly lesson is looked at on its first day only, and a weekly request still waiting isn't looked at,
  # until parents ask for more.
  class OtherPlans
    # user: nil when nobody is signed in. learner: nil for a child not added yet; not saved yet for
    # someone's own first booking. times: [[starts_at, ends_at]].
    def initialize(user, learner, coach_profile, times)
      @user = user
      @learner = learner
      @coach = coach_profile
      @times = times
    end

    # nil when there is nothing to say.
    def line
      return if @user.nil? || @learner.nil?
      return unless own? || Children.acting_for(@user).include?(@learner)

      [ away_line, also_line ].compact.join(" ").presence
    end

    private

    def own? = @learner.user_id == @user.id
    def who(you, they) = own? ? "You #{you}" : "#{Family.first_name(@learner.name, @user)} #{they}"

    def away_line
      days = @times.map { |from, _| from.in_time_zone.to_date }
      found = StudentHoliday.where(learner: @learner, coach_profile: [ nil, @coach ]).order(:starts_on).select do |holiday|
        days.any? { _1.between?(holiday.starts_on, holiday.ends_on) }
      end
      "#{who('are', 'is')} away #{found.map { dates(_1.starts_on, _1.ends_on) }.uniq.to_sentence}." if found.any?
    end

    # "14 to 15 Jan", "30 Jan to 2 Feb" or "on 14 Jan".
    def dates(from, to)
      last = to.strftime("%-d %b")
      return "on #{last}" if from == to

      "#{from.strftime(from.beginning_of_month == to.beginning_of_month ? '%-d' : '%-d %b')} to #{last}"
    end

    def also_line
      found = (lessons + requests + classes + taught).select { |time, _| booked_over?(time) }.sort_by { |time, _| time.starts_at }
      "#{who('also have', 'also has')} #{found.map(&:last).to_sentence}." if found.any?
    end

    def booked_over?(time) = @times.any? { |from, to| Overlap.overlaps?(time.starts_at, time.ends_at, from, to) }

    # Each: [ what has the starts_at and ends_at, its words ].
    def lessons
      family(Family.lessons(@user)).where(status: "confirmed").includes(coach_profile: :user)
                                   .map { [ _1, "a lesson with #{coach_of(_1)} on #{Copy.day_time(_1.starts_at)}" ] }
    end

    # This coach's own are refused with their own words (Requests::Book, book_asked_already).
    def requests
      family(Family.lessons(@user)).where(status: "waiting_for_coach").where.not(coach_profile: @coach).includes(:booking_times, coach_profile: :user)
                                   .flat_map { |lesson| lesson.times.map { [ _1, "a request to #{coach_of(lesson)} for #{Copy.day_time(_1.starts_at)}" ] } }
    end

    def classes
      family(Family.places(@user)).confirmed.includes(group_class: { coach_profile: :user }).map(&:group_class)
                                  .map { [ _1, "a class with #{coach_of(_1)} on #{Copy.day_time(_1.starts_at)}" ] }
    end

    # A coach who books for themself, while they teach: "You also have a lesson with Marcus on Thu 14 Jan, 4:30 pm."
    def taught
      coach = @user.coach_profile if own?
      return [] unless coach

      then_on = ->(records) { records.where("starts_at < ? AND ends_at > ?", @times.map(&:last).max, @times.map(&:first).min) }
      then_on.(Lesson.where(coach_profile: coach, status: "confirmed")).includes(:learner)
             .map { [ _1, "a lesson with #{Copy.first_name(_1.learner.name)} on #{Copy.day_time(_1.starts_at)}" ] } +
        then_on.(GroupClass.where(coach_profile: coach, status: "open")).map { [ _1, "a class to teach on #{Copy.day_time(_1.starts_at)}" ] }
    end

    def family(records) = records.where(learner: @learner)
    def coach_of(record) = Copy.first_name(record.coach_profile.user.name)
  end
end
