module GroupClasses
  # How the coach shares a class (as LessonLinks::Share): its address, a heading and the ready-made
  # message, for WhatsApp or anywhere else.
  #   heading  "Beginners' clinic with Daniel Reyes" (the title, else "Tennis group class with Daniel Reyes")
  #   message  "Hi, I'm running a tennis group class: Wed 16 Dec, 8:00 am at Kallang Tennis Centre,
  #            for up to 6 students. See the details and join here: hicoach.app/g/K7QM4-XP2RD"
  #            (with a title: "Hi, I'm running a group class, Beginners' clinic: Wed 16 Dec, ...")
  # A weekly class shares its one link, whichever week is asked about:
  #   message  "Hi, I'm running a weekly tennis group class: every Wednesday, 8:00 am at Kallang
  #            Tennis Centre, for up to 6 students. See the details and join here: ..."
  module Share
    def self.call(group_class)
      shown = WebAddress.shown(group_class.url)
      { url: group_class.url, shown: shown, code: group_class.shared_code,
        heading: "#{group_class.every_week_title} with #{group_class.coach_profile.user.name}",
        message: "Hi, I'm running a #{what(group_class)}: #{time_of(group_class)} at " \
                 "#{group_class.location_name}, for up to #{group_class.capacity} students. " \
                 "See the details and join here: #{shown}" }
    end

    # "tennis group class", "weekly tennis group class", or with a title "group class, Beginners' clinic".
    def self.what(group_class)
      title = (group_class.weekly? ? group_class.group_class_series : group_class).title.presence
      weekly = "weekly " if group_class.weekly?
      title ? "#{weekly}group class, #{title}" : "#{weekly}#{group_class.sport.name.downcase} group class"
    end

    # "Wed 16 Dec, 8:00 am", or "every Wednesday, 8:00 am" for a weekly class.
    def self.time_of(group_class)
      return Copy.day_time(group_class.starts_at) unless group_class.weekly?

      "every #{group_class.group_class_series.weekday_name}, #{Copy.time(group_class.starts_at)}"
    end
  end
end
