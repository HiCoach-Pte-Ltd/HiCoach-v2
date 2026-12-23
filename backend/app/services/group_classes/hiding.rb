module GroupClasses
  # Hiding a class from a student (spec, "Hiding a class from a student", Joshua, 11 Dec 2026). The
  # coach picks from their students on the class's screen; for a weekly class it counts for every
  # week. The class is then left off the coach's booking page for them, and its link takes them to
  # that page, which says "This class is no longer available.". Nothing says it was hidden.
  #
  # A class is hidden from logins: the student's own, and for a child every parent's, and whoever pays
  # the coach for them. So a class hidden from Chloe can't be opened by Lisa for Chloe's brother
  # either. Someone who has a place in it (or pays for one cancelled late) keeps its page, so it can't
  # be hidden from a student when any of those logins does. Hiding it takes them off its waiting list.
  class Hiding
    # Whether this login can't see the class. user: nil for someone not signed in, who sees it. Someone
    # with a place in it always does, to see what they pay and to cancel: a parent linked to a child
    # after the class was hidden from them, say.
    def self.hidden_from?(group_class, user, now:)
      return false unless user && hidden_ids(user, [ group_class.coach_profile ]).include?(group_class.group_class_series_id || group_class.id)

      places(group_class, now).and(GroupClassPlace.where(id: Family.places(user).select(:id))).none? &&
        members(group_class).where(id: Family.members(user).select(:id)).none?
    end

    # Every place in the class still to come, held, being paid for or cancelled late; for a weekly class
    # in any week to come.
    def self.places(group_class, now)
      classes = group_class.weekly? ? group_class.group_class_series.group_classes.where(status: "open").where("starts_at > ?", now) : group_class
      GroupClassPlace.where(group_class: classes, id: GroupClassPlace.paid_for.or(GroupClassPlace.paying).or(GroupClassPlace.giving).select(:id))
    end

    # Everyone who comes to a weekly class every week; nobody for a one-off class.
    def self.members(group_class)
      GroupClassMember.confirmed.where(group_class_series_id: group_class.group_class_series_id)
    end

    # The classes of these coaches hidden from a login: the ids of one-off classes and of weekly ones. Someone it
    # pays one coach for counts for that coach's classes only.
    def self.hidden_ids(user, coaches)
      own = Learner.where(user_id: user.id).ids + Family.child_ids(user)
      paid_for = CoachStudent.where(coach_profile: coaches, payer_id: user.id).pluck(:coach_profile_id, :learner_id)
      hidings = GroupClassHiding.where(learner_id: own + paid_for.map(&:last)).includes(:group_class, :group_class_series)
      hidings.select { own.include?(_1.learner_id) || paid_for.include?([ (_1.group_class || _1.group_class_series).coach_profile_id, _1.learner_id ]) }
             .to_set { _1.group_class_series_id || _1.group_class_id }
    end

    # The students it is hidden from, by name.
    def self.names(classes)
      weekly, single = classes.partition(&:weekly?)
      GroupClassHiding.where(group_class_id: single.map(&:id)).or(GroupClassHiding.where(group_class_series_id: weekly.map(&:group_class_series_id)))
                      .joins(:learner).order("learners.name").pluck(:group_class_series_id, :group_class_id, "learners.name")
                      .group_by { |series_id, class_id, _| series_id || class_id }.transform_values { |rows| rows.map(&:last) }
    end

    def initialize(group_class, now:)
      @class = group_class
      @coach = group_class.coach_profile
      @now = now
    end

    # What the coach picks from: each of their students by name, as in the class's own list, with
    # hidden, and why_not, which says why it can't be hidden from them, or is null.
    def students
      pairs = @coach.coach_students.includes(:learner, :payer).order(:created_at, :id).to_a.uniq(&:learner_id)
      hidden = hidings.pluck(:learner_id)
      read_logins(pairs.map(&:learner_id) + taken.map(&:first))
      pairs.map do |pair|
        learner = pair.learner
        { learner_id: learner.id, learner_name: learner.name, learner_age: Copy.learner_age(learner, @now),
          payer_name: (pair.payer.name if learner.user_id != pair.payer_id), hidden: hidden.include?(learner.id),
          why_not: why_not(learner.id) }
      end.sort_by { [ _1[:learner_name].downcase, _1[:learner_id] ] }
    end

    # Hides it from these students and nobody else. changed: the students the coach ticked or unticked; the
    # others stay as they are now, as another phone may have changed them since (nil: all). Refused:
    # class_started, class_hide_student (not one of the coach's), class_hide_place (someone with a place in it).
    def save(learner_ids, changed: nil)
      ids = learner_ids.map(&:to_s).uniq
      CoachLock.with(@coach) do
        refuse("class_started") unless @class.reload.to_come?(@now)

        if changed.is_a?(Array)
          changed = changed.map(&:to_s)
          ids = (hidings.pluck(:learner_id) - changed) | (ids & changed)
        end
        fresh = ids - hidings.pluck(:learner_id)
        refuse("class_hide_student") unless (fresh - @coach.coach_students.pluck(:learner_id)).empty?
        refuse("class_hide_place") if fresh.any? { why_not(_1) }

        hidings.where.not(learner_id: ids).delete_all
        fresh.each { GroupClassHiding.create!(learner_id: _1, **GroupClassHiding.key_for(@class)) }
        off_the_list(fresh)
      end
    end

    private

    def hidings = GroupClassHiding.for_class(@class)

    def why_not(learner_id)
      return "Has a place in it" if taken.map(&:first).include?(learner_id)

      "Someone in the family has a place in it" if logins(learner_id).intersect?(inside)
    end

    # The logins that have a place in the class, or pay for one.
    def inside = @inside ||= taken.flat_map { |learner_id, payer_id| [ payer_id, *logins(learner_id) ] }.uniq

    # [learner, payer] of everyone with a place.
    def taken
      @taken ||= [ self.class.places(@class, @now), self.class.members(@class) ].flat_map { _1.pluck(:learner_id, :payer_id) }
    end

    # Who books for a student: their own login, a child's parents, and whoever pays this coach for them.
    def logins(learner_id)
      read_logins([ learner_id ]) unless @logins&.key?(learner_id)
      @logins[learner_id]
    end

    # The same for many students at once, with three queries however many there are.
    def read_logins(learner_ids)
      pairs = Learner.where(id: learner_ids).pluck(:id, :user_id) + GuardianLink.where(learner_id: learner_ids).pluck(:learner_id, :parent_id) +
              @coach.coach_students.where(learner_id: learner_ids).pluck(:learner_id, :payer_id)
      found = pairs.group_by(&:first).transform_values { |rows| rows.filter_map(&:last).uniq }
      (@logins ||= {}).merge!(learner_ids.index_with { found.fetch(_1, []) })
    end

    # They aren't told: the class is simply not there for them any more.
    def off_the_list(learner_ids)
      hidden = learner_ids.flat_map { logins(_1) }
      waits = WaitingList.waits(@class.weekly? ? @class.group_class_series.group_classes : @class)
      gone = waits.select { (logins(_1.learner_id) + [ _1.payer_id ]).intersect?(hidden) }
      waits.where(id: gone.map(&:id)).finish!("closed", now: @now)
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
