module GroupClasses
  # The checks for too few students (spec, "Group classes", "Weekly classes" and "Leaving and
  # cancelling a class", 8 Dec 2026). A class with fewer students than it needs is cancelled, and
  # nobody is charged. Each week of a weekly class is checked on its own: only that week is
  # cancelled, its time is free for that week, and the students keep their places in later weeks. A
  # class nobody is in is cancelled the same way. The students in it are told (class_cancelled) and
  # so is the coach (class_too_few, with check "night_before" or "window").
  #
  # There are two checks:
  #   call       from 8 pm the night before (GroupClass#night_check_at).
  #   at_window  once more when the class's cancellation window closes, when that is later than
  #              8 pm the night before (GroupClass#window_check_at): until then a student can
  #              still leave for free, so the class can fall short after the first check. A class
  #              whose window has closed by 8 pm has the first check only.
  # A student who cancelled late and pays for their place still counts, unless the coach chose
  # otherwise (LateCancel). After its last check a class runs with whoever is in it. A class made
  # after a check isn't given that check. A class is given each check once (night_checked_at,
  # window_checked_at), at the first run after it is due: a run missed at its time is made up,
  # until the class starts. A class whose check fails is reported and tried again at the next run, and doesn't stop
  # the others.
  module MinimumCheck
    # Both checks fall less than this long before the class starts: 8 pm the night before a class
    # at 11:59 pm is 27 hours 59 minutes before it.
    LOOKAHEAD = 28.hours

    # The classes the 8 pm check cancelled.
    def self.call(now:)
      unchecked(now, :night_checked_at).select { due?(_1, _1.night_check_at, now) }.filter_map { check(_1, now, window: false) }
    end

    # The classes the check at the cancellation window cancelled.
    def self.at_window(now:)
      unchecked(now, :window_checked_at).select { due?(_1, _1.window_check_at, now) }.filter_map { check(_1, now, window: true) }
    end

    # Open classes still to come that haven't had this check.
    def self.unchecked(now, stamp)
      GroupClass.where(status: "open", stamp => nil).where("starts_at > ? AND starts_at < ?", now, now + LOOKAHEAD)
                .includes(:coach_profile).order(:starts_at, :id)
    end

    # The check's time has come, and the class was made before it.
    def self.due?(group_class, at, now) = at.present? && at <= now && group_class.created_at < at

    def self.check(group_class, now, window:)
      stamp = window ? :window_checked_at : :night_checked_at
      coach = group_class.coach_profile
      CoachLock.with(coach) do
        group_class.reload
        next unless group_class.status == "open" && group_class[stamp].nil?

        group_class.update!(stamp => now)
        next unless group_class.counted < group_class.min_students

        cancel(group_class, now, window: window)
        group_class
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { class_not_checked: group_class.id })
      nil
    end

    # Cancels it for too few students, and tells them and the coach. Run it inside the coach's lock.
    def self.cancel(group_class, now, window:)
      joined = group_class.joined
      Close.call([ group_class ], reason: "too_few", now: now)
      Notify.record(user: group_class.coach_profile.user, kind: "class_too_few",
                    data: { group_class_id: group_class.id, title: group_class.shown_title,
                            starts_at: group_class.starts_at.in_time_zone.iso8601, joined: joined,
                            min_students: group_class.min_students, weekly: group_class.weekly?,
                            check: window ? "window" : "night_before" })
    end

    private_class_method :check, :unchecked, :due?
  end
end
