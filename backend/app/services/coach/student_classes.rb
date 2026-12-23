module Coach
  # The places a coach's students have had, or have, in the coach's group classes, for the Students tab and a
  # student's page. A class counts as one lesson there, as in "Hours taught" (TaughtTime).
  module StudentClasses
    # A class that ran with them in it, and that the coach came to.
    def self.taught(coach, learner_ids, now)
      places(coach, learner_ids).confirmed.not_missed.where(group_classes: { status: "open", ends_at: ..now })
    end

    # A class they are in that hasn't ended.
    def self.ahead(coach, learner_ids, now)
      places(coach, learner_ids).confirmed.where(group_classes: { status: "open" }).where("group_classes.ends_at > ?", now)
    end

    # What is behind them: a class that is over or was cancelled, and a place given up late, which is paid for. A place
    # given up free is left out.
    def self.past(coach, learner_id, now)
      had = places(coach, learner_id).confirmed
      over = had.where.not(group_classes: { status: "open" }).or(had.where(group_classes: { ends_at: ..now }))
      over.or(places(coach, learner_id).late.where.not(group_class_id: had.select(:group_class_id)))
    end

    # learner_ids: nil for everyone's.
    def self.places(coach, learner_ids)
      all = GroupClassPlace.joins(:group_class).where(group_classes: { coach_profile_id: coach.id })
      learner_ids ? all.where(learner_id: learner_ids) : all
    end
    private_class_method :places
  end
end
