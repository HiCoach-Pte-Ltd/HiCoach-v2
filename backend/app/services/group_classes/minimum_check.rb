module GroupClasses
  # The checks for too few students (spec, "Group classes", "Weekly classes" and "Leaving and
  # cancelling a class", 8 Dec 2026). A class with fewer students than it needs is cancelled, and
  # nobody is charged. Each week of a weekly class is checked on its own: only that week is
  # cancelled, its time is free for that week, and the students keep their places in later weeks. A
  # class nobody is in is cancelled the same way. The students in it are told (class_cancelled) and
  # so is the coach (class_too_few, with check "night_before" or "window").
  #
  # There are two checks:
  #   call       at 8 pm the night before: every class that starts tomorrow (Singapore date).
  #   at_window  once more when the class's cancellation window closes, when that is later than
  #              8 pm the night before (GroupClass#window_check_at): until then a student can
  #              still leave for free, so the class can fall short after the first check. A class
  #              whose window has closed by 8 pm has the first check only.
  # After its last check a class runs with whoever is in it. A class made after a check isn't
  # given that check. Idempotent: a cancelled class isn't open, and a class is given its window
  # check once (window_checked_at).
  module MinimumCheck
    # A window that closes later than 8 pm the night before closes less than this long before the
    # class starts.
    WINDOW_LOOKAHEAD = 28.hours

    # The classes the 8 pm check cancelled.
    def self.call(now:)
      tomorrow = now.in_time_zone.to_date + 1
      due = GroupClass.where(status: "open", starts_at: tomorrow.in_time_zone...(tomorrow + 1).in_time_zone)
                      .includes(:coach_profile).order(:starts_at, :id).to_a
      due.filter_map { check(_1, now, window: false) }
    end

    # The classes the check at the cancellation window cancelled.
    def self.at_window(now:)
      due = GroupClass.where(status: "open", window_checked_at: nil).where("starts_at > ? AND starts_at < ?", now, now + WINDOW_LOOKAHEAD)
                      .includes(:coach_profile).order(:starts_at, :id).select { window_due?(_1, now) }
      due.filter_map { check(_1, now, window: true) }
    end

    # Its window has closed, later than 8 pm the night before, and the class was made before then.
    def self.window_due?(group_class, now)
      at = group_class.window_check_at
      at.present? && at <= now && group_class.created_at < at
    end

    def self.check(group_class, now, window:)
      coach = group_class.coach_profile
      CoachLock.with(coach) do
        group_class.reload
        next unless group_class.status == "open" && (!window || group_class.window_checked_at.nil?)

        group_class.update!(window_checked_at: now) if window
        joined = group_class.joined
        next unless joined < group_class.min_students

        Close.call([ group_class ], reason: "too_few", now: now)
        Notify.record(user: coach.user, kind: "class_too_few",
                      data: { group_class_id: group_class.id, title: group_class.shown_title,
                              starts_at: group_class.starts_at.in_time_zone.iso8601, joined: joined,
                              min_students: group_class.min_students, weekly: group_class.weekly?,
                              check: window ? "window" : "night_before" })
        group_class
      end
    end

    private_class_method :check, :window_due?
  end
end
