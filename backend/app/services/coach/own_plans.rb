module Coach
  # What the coach has on themselves with another coach, as a student or for a child they are a parent of, at the
  # times a request asks for: said before they accept, and stops nothing (spec, "Google Calendar sync").
  #   "You have a lesson with Nadia on Mon 11 Jan, 10:00 am."
  #   "Your child Chloe has a class with Mia on Thu 14 Jan, 4:30 pm."
  # Never what a student of theirs has on: only the login's own, and its children's. Read once for all the requests.
  class OwnPlans
    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    # times: anything with starts_at and ends_at. nil when there is nothing to say.
    def line(times)
      found = plans.select { |booked, _| times.any? { Overlap.overlaps?(booked.starts_at, booked.ends_at, _1.starts_at, _1.ends_at) } }
      found.map(&:last).join(" ").presence
    end

    private

    def plans
      @plans ||= people.empty? ? [] : (lessons + classes).sort_by { _1.first.starts_at }
    end

    # The login itself and the children it is a parent of (Family.child_ids).
    def people
      @people ||= Learner.where(user_id: @coach.user_id)
                         .or(Learner.where(user_id: nil, id: GuardianLink.where(parent_id: @coach.user_id).select(:learner_id))).index_by(&:id)
    end

    def lessons
      Lesson.where(status: "confirmed", learner_id: people.keys, ends_at: @now..).where.not(coach_profile: @coach)
            .includes(coach_profile: :user).map { [ _1, words(_1.learner_id, "lesson", _1) ] }
    end

    def classes
      GroupClassPlace.confirmed.where(learner_id: people.keys).joins(:group_class)
                     .merge(GroupClass.where(status: "open", ends_at: @now..).where.not(coach_profile: @coach))
                     .includes(group_class: { coach_profile: :user }).map { [ _1.group_class, words(_1.learner_id, "class", _1.group_class) ] }
    end

    def words(learner_id, what, booked)
      learner = people.fetch(learner_id)
      who = learner.user_id == @coach.user_id ? "You have" : "Your child #{Copy.first_name(learner.name)} has"
      "#{who} a #{what} with #{Copy.first_name(booked.coach_profile.user.name)} on #{Copy.day_time(booked.starts_at)}."
    end
  end
end
