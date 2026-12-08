module GroupClasses
  # How the coach shares a class (as LessonLinks::Share): its address, a heading and the ready-made
  # message, for WhatsApp or anywhere else.
  #   heading  "Beginners' clinic with Daniel Reyes" (the title, else "Tennis group class with Daniel Reyes")
  #   message  "Hi, I'm running a tennis group class: Wed 16 Dec, 8:00 am at Kallang Tennis Centre,
  #            for up to 6 students. See the details and join here: hicoach.app/g/K7QM4-XP2RD"
  #            (with a title: "Hi, I'm running a group class, Beginners' clinic: Wed 16 Dec, ...")
  module Share
    def self.call(group_class)
      shown = WebAddress.shown(group_class.url)
      { url: group_class.url, shown: shown, code: group_class.display_code,
        heading: "#{group_class.shown_title} with #{group_class.coach_profile.user.name}",
        message: "Hi, I'm running a #{what(group_class)}: #{Copy.day_time(group_class.starts_at)} at " \
                 "#{group_class.location_name}, for up to #{group_class.capacity} students. " \
                 "See the details and join here: #{shown}" }
    end

    def self.what(group_class)
      title = group_class.title.presence
      title ? "group class, #{title}" : "#{group_class.sport.name.downcase} group class"
    end
    private_class_method :what
  end
end
