module GroupClasses
  # The check at 8 pm the night before (spec, "Group classes" and "Weekly classes", 8 Dec 2026): a
  # class that starts tomorrow (Singapore date) with fewer students than it needs is cancelled, and
  # nobody is charged. Each week of a weekly class is checked on its own: only that week is
  # cancelled, its time is free for that week, and the students keep their places in later weeks. A
  # class nobody is in is cancelled the same way. The students in it are told (class_cancelled) and
  # so is the coach (class_too_few). A class made, or joined, after 8 pm isn't checked again.
  # Idempotent: a cancelled class isn't open, so a second run finds nothing.
  module MinimumCheck
    # The classes cancelled.
    def self.call(now:)
      tomorrow = now.in_time_zone.to_date + 1
      due = GroupClass.where(status: "open", starts_at: tomorrow.in_time_zone...(tomorrow + 1).in_time_zone)
                      .includes(:coach_profile).order(:starts_at, :id).to_a
      due.filter_map { check(_1, now) }
    end

    def self.check(group_class, now)
      coach = group_class.coach_profile
      CoachLock.with(coach) do
        group_class.reload
        joined = group_class.joined
        next unless group_class.status == "open" && joined < group_class.min_students

        Close.call([ group_class ], reason: "too_few", now: now)
        Notify.record(user: coach.user, kind: "class_too_few",
                      data: { group_class_id: group_class.id, title: group_class.shown_title,
                              starts_at: group_class.starts_at.in_time_zone.iso8601, joined: joined,
                              min_students: group_class.min_students, weekly: group_class.weekly? })
        group_class
      end
    end

    private_class_method :check
  end
end
