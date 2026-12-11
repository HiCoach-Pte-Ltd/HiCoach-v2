module GroupClasses
  # Learners take their places in a class: by joining it (Join), or from its waiting list
  # (GivePlaces). Run it inside the coach's lock, once it is known there is space.
  module TakePlaces
    # classes: the classes they get a place in; a week that is full is left out. every_week: they
    # become members of the weekly class too, with a place in the weeks made later.
    # free_until: they can give the place up free until then, however late that is (LateCancel).
    def self.call(learners, payer:, classes:, now:, every_week: false, free_until: nil)
      coach = classes.first.coach_profile
      series = classes.first.group_class_series if every_week
      empty = classes.reject { _1.weekly? || _1.joined.positive? }
      learners.each do |learner|
        classes.each { take(_1, learner, payer, free_until) }
        series&.members&.find_or_initialize_by(learner: learner)&.update!(payer: payer, status: "confirmed")
        CoachStudent.find_or_create_by!(coach_profile: coach, payer: payer, learner: learner) { _1.joined_on = now.in_time_zone.to_date }
        payer.update!(roles: payer.roles | [ learner.user_id == payer.id ? "student" : "parent" ])
      end
      # Their place in line is done with. One week of a weekly class keeps it, for the rest.
      WaitingList.waits(classes.first).where(learner: learners).finish!("given", now: now) if every_week || !classes.first.weekly?
      classes.each { LateCancel.free_taken(_1) }
      # A one-off class holds the coach's time from its first student on.
      empty.each { Requests::DeclineCompeting.call(coach, starts_at: _1.starts_at, ends_at: _1.ends_at, except: [], now: now) }
    end

    def self.take(group_class, learner, payer, free_until)
      place = group_class.places.find_or_initialize_by(learner: learner)
      return unless (place.persisted? && place.status == "confirmed") || group_class.joined < group_class.capacity

      place.update!(payer: payer, status: "confirmed", free_until: free_until)
    end
    private_class_method :take
  end
end
