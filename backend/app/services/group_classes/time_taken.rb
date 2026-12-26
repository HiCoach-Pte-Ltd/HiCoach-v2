module GroupClasses
  # Something else has the time of a one-off class nobody is in, which doesn't hold it: the class closes as "taken", its
  # page says so, and the coach is told (class_taken). Run it inside the coach's lock.
  module TimeTaken
    def self.call(group_class)
      group_class.update!(status: "taken")
      Notify.record(user: group_class.coach_profile.user, kind: "class_taken",
                    data: { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601 })
    end

    # Those a coach's newly taken time closes. One whose card is being asked for a place stays: Join looks again when that is done.
    # shortcut: if that payment then isn't approved, the class stays open until somebody presses Join; close it from
    # ClassPaymentsJob if it ever matters.
    def self.empty(coach_profile, now:)
      GroupClass.where(coach_profile: coach_profile, status: "open", group_class_series_id: nil, starts_at: now..)
                .where.not(id: GroupClassPlace.where(status: %w[confirmed paying giving]).select(:group_class_id))
    end
  end
end
