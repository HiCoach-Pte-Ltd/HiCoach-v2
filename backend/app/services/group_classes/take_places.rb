module GroupClasses
  # Learners take their places in a class: by joining it (Join), or from its waiting list
  # (GivePlaces). Run it inside the coach's lock, once it is known there is space.
  module TakePlaces
    # classes: the classes they get a place in; a week that is full is left out. every_week: they
    # become members of the weekly class too, with a place in the weeks made later.
    # monthly: they pay for the weekly class by the month from now on; someone who does already goes on
    # doing so. free_until: they can give the place up free until then, however late that is (LateCancel).
    def self.call(learners, payer:, classes:, now:, every_week: false, free_until: nil, monthly: false)
      coach = classes.first.coach_profile
      series = classes.first.group_class_series if every_week
      empty = classes.reject { _1.weekly? || _1.joined.positive? }
      learners.each do |learner|
        # A member first: how they pay is kept on each place (GroupClassPlace#monthly).
        member = join_series(series, learner, payer, monthly) if series
        there = classes.select { member.nil? || member.there_on?(_1.starts_at.in_time_zone.to_date) }
        there.each { take(_1, learner, payer, free_until) }
        CoachStudent.find_or_create_by!(coach_profile: coach, payer: payer, learner: learner) { _1.joined_on = now.in_time_zone.to_date }
        payer.update!(roles: payer.roles | [ learner.user_id == payer.id ? "student" : "parent" ])
      end
      classes.each do |group_class|
        # Their place in line for it is done with. Once it is full again, the next place that opens
        # is said afresh to those told of this one (GivePlaces).
        WaitingList.waits(group_class).where(learner: learners).finish!("given", now: now)
        WaitingList.waits(group_class).where.not(told_at: nil).update_all(told_at: nil) if group_class.joined >= group_class.capacity
        LateCancel.free_taken(group_class)
      end
      # A one-off class holds the coach's time from its first student on.
      empty.each { Requests::DeclineCompeting.call(coach, starts_at: _1.starts_at, ends_at: _1.ends_at, except: [], now: now) }
    end

    def self.join_series(series, learner, payer, monthly)
      member = series.members.find_or_initialize_by(learner: learner)
      member.assign_attributes(pays_monthly: false, leaves_on: nil) unless member.persisted? && member.status == "confirmed"
      member.pays_monthly = true if monthly
      member.update!(payer: payer, status: "confirmed")
      member
    end

    def self.take(group_class, learner, payer, free_until)
      place = group_class.places.find_or_initialize_by(learner: learner)
      return unless (place.persisted? && place.status == "confirmed") || group_class.joined < group_class.capacity

      place.update!(payer: payer, status: "confirmed", free_until: free_until)
    end
    private_class_method :join_series, :take
  end
end
