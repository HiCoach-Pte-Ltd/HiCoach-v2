module GroupClasses
  # Someone waited for a class and got no place. They are told once when it has started (class_wait_passed), and for a
  # week of a weekly class once more each time a place for every week comes free after that (class_every_week_open).
  # GiveClassPlacesJob runs it every 10 minutes.
  #
  # Their GroupClassWait is then "passed". Its told_at says they know of the place every week that is free now;
  # TakePlaces empties it when the weekly class is full again. Someone told of a place that week, and still free when
  # the class started, chose not to take it: they are told neither.
  module WaitedInVain
    # A class that started longer ago than this ends its list without a word: the jobs were down, and it is old news.
    LATE = 1.day
    # Someone who waited longer ago than this isn't told of a place any more.
    REMEMBERED = 6.months

    def self.call(now:)
      # One closed because its time was taken (TimeTaken) too: they weren't told then.
      GroupClass.where(status: %w[open completed taken], starts_at: (now - LATE)..now).where(id: GroupClassWait.waiting.where(told_at: nil).select(:group_class_id))
                .find_each { |group_class| each_reported(group_class) { passed(group_class, now) } }
      # Nobody can join while HiCoach is closed for a short while: they are told once it is open.
      return if Paused.on?

      GroupClassSeries.where(id: remembered(now).select("group_classes.group_class_series_id"))
                      .find_each { |series| each_reported(series) { every_week(series, now) } }
    end

    # The class has started.
    def self.passed(group_class, now)
      CoachLock.with(group_class.coach_profile) do
        waits = reachable(WaitingList.takers(group_class).select { _1.told_at.nil? })
        GroupClassWait.where(id: waits).finish!("passed", now: now)
        may_open = every_week_can_open(group_class, waits, now)
        tell(waits, "class_wait_passed", group_class, group_class.shown_title) { |mine| mine.intersect?(may_open) }
      end
    end

    # Those a place for every week can still come free for: the weekly class goes on, and they aren't in it already.
    def self.every_week_can_open(group_class, waits, now)
      series = group_class.group_class_series
      return [] unless series&.group_classes&.where(status: "open")&.exists?(starts_at: now..)

      members = series.members.confirmed.pluck(:learner_id)
      waits.reject { members.include?(_1.learner_id) }
    end

    # A place for every week is free: from the next class still to come, once nobody in line for that one goes first.
    def self.every_week(series, now)
      CoachLock.with(series.coach_profile) do
        coming = series.group_classes.where(status: "open").where("starts_at > ?", now).order(:starts_at).first
        next unless coming && WaitingList.spaces_every_week(series).positive? && WaitingList.spaces(coming).positive? && !WaitingList.ahead?(coming, now)

        knows = series.members.confirmed.pluck(:learner_id) + WaitingList.waits(series.group_classes.where("starts_at > ?", now)).pluck(:learner_id)
        waits = remembered(now).where(group_classes: { group_class_series_id: series.id }).where.not(learner_id: knows).includes(:learner, :payer).in_line.to_a
        waits = reachable(waits).reject { Hiding.hidden_from?(coming, _1.payer, now: now) }
        GroupClassWait.where(id: waits).update_all(told_at: now, updated_at: now)
        tell(waits, "class_every_week_open", coming, series.shown_title)
      end
    end

    # Those who waited for a week of a weekly class and haven't been told of the place that is free now.
    def self.remembered(now) = GroupClassWait.where(status: "passed", told_at: nil, ended_at: (now - REMEMBERED)..).joins(:group_class).where.not(group_classes: { group_class_series_id: nil })

    # Not an account that is off or stopped from booking, nor a parent who isn't the child's parent any more.
    def self.reachable(waits)
      stopped = BookingStop.standing.where(user_id: waits.map(&:payer_id)).pluck(:user_id)
      waits.reject do |wait|
        stopped.include?(wait.payer_id) || Identity::Access.refused?(wait.payer) ||
          (wait.learner.user_id != wait.payer_id && Family.child_ids(wait.payer).exclude?(wait.learner_id))
      end
    end

    # The block says whether every_week is true for a payer's waits; it is for a notice of a place every week.
    def self.tell(waits, kind, group_class, title)
      waits.group_by(&:payer).each do |payer, mine|
        Notify.record(user: payer, kind: kind,
                      data: { group_class_id: group_class.id, title: title, starts_at: group_class.starts_at.in_time_zone.iso8601, wait_id: mine.first.id,
                              coach_name: group_class.coach_profile.user.name, every_week: block_given? ? yield(mine) : true, learner_names: mine.map(&:learner).uniq.sort_by { [ _1.user_id ? 0 : 1, _1.name ] }.map(&:name) })
      end
    end

    # One that fails is reported, and the rest are still told.
    def self.each_reported(record)
      yield
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { waiting_not_told: "#{record.class} #{record.id}" })
    end
    private_class_method :passed, :every_week_can_open, :every_week, :remembered, :reachable, :tell, :each_reported
  end
end
