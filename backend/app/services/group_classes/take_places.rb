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
        member = join_series(series, learner, payer, monthly, classes.first) if series
        there = classes.select { member.nil? || member.there_on?(_1.starts_at.in_time_zone.to_date) }
        there.each { take(_1, learner, payer, free_until) }
        end_tries(there, learner)
        CoachStudent.find_or_create_by!(coach_profile: coach, payer: payer, learner: learner) { _1.joined_on = now.in_time_zone.to_date }
        payer.update!(roles: payer.roles | [ learner.user_id == payer.id ? "student" : "parent" ])
      end
      # Their places in line are done with. A class that is full again has no open place anyone was
      # told of: the next one that opens is told afresh.
      WaitingList.waits(classes).where(learner: learners).finish!("given", now: now)
      WaitingList.waits(classes.select { _1.joined >= _1.capacity }).update_all(told_at: nil)
      if series && WaitingList.spaces_every_week(series) < 1
        GroupClassWait.where(status: "passed", group_class: series.group_classes).update_all(told_at: nil)
      end
      classes.each { LateCancel.free_taken(_1) }
      # A one-off class holds the coach's time from its first student on.
      empty.each { Requests::DeclineCompeting.call(coach, starts_at: _1.starts_at, ends_at: _1.ends_at, except: [], now: now) }
    end

    # A learner who is in the class now, whose other parent was asking for the same place (paying, giving): that
    # try is over, so it can't take the place later, and ClassPaymentsJob lets its hold go. Run it inside the
    # coach's lock.
    def self.end_tries(classes, learner)
      mine = GroupClassPlace.where(group_class: classes, learner: learner)
      mine.where(status: %w[paying giving], group_class_id: mine.confirmed.select(:group_class_id))
          .update_all(status: "cancelled", updated_at: Time.current)
    end

    # first: the first class they get a place in. Someone whose last day (leaves_on) is before it joins anew, as
    # after leaving: a month paid before isn't theirs to be told about (Subscriptions.tell_before_first_hold).
    def self.join_series(series, learner, payer, monthly, first)
      member = series.members.find_or_initialize_by(learner: learner)
      there = member.persisted? && member.status == "confirmed" && member.there_on?(first.starts_at.in_time_zone.to_date)
      member.cancelled_at = Time.current if !there && member.leaves_on
      member.assign_attributes(pays_monthly: false, leaves_on: nil) unless there
      member.pays_monthly = true if monthly
      member.update!(payer: payer, status: "confirmed")
      member
    end

    def self.take(group_class, learner, payer, free_until)
      place = group_class.place_for(learner, payer)
      # A week the other parent has them in stays with that parent, whose card is held for it. Saved all the same:
      # a month just paid may cover it (GroupClassPlace#monthly), and ClassPaymentsJob then lets that hold go.
      return place.save! if place.status == "confirmed" && place.payer_id && place.payer_id != payer.id
      return unless (place.persisted? && place.status == "confirmed") || group_class.joined < group_class.capacity

      place.update!(payer: payer, status: "confirmed", free_until: free_until, free_from_notice: false)
    end
    private_class_method :join_series, :take
  end
end
