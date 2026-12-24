module Student
  module App
    # How the phone app's student screens name things (spec, "Simpler student screens, 11 Dec 2026"): shorter
    # than hicoach.app's sentences, and the same on every screen.
    module Words
      # "Tennis with Daniel": the sport and the coach, or the lesson's own title in place of the sport. A
      # weekly lesson is named the same way. Asked for as a group class, it is "Tennis group class with Daniel".
      def self.lesson(record)
        name = record.for_class? ? Coach::LessonDetailLines.title(record) : record.title.presence || record.sport.name
        with_coach(name, record.coach_profile)
      end

      def self.group_class(group_class) = with_coach(group_class.shown_title, group_class.coach_profile)

      # Whose lesson it is: "Chloe", or the login's own first name. nil on a link for a student HiCoach doesn't
      # know yet.
      def self.who(learner, user)
        return Copy.first_name(learner.name) if learner.user_id == user.id

        learner.name unless learner.name == LessonLinks::Create::NEW_STUDENT
      end

      # "Today", or "Sat 19 Dec"; "Fri 12 Dec 2025" for a day of an earlier year.
      def self.day(time, now) = time.in_time_zone.to_date == now.in_time_zone.to_date ? "Today" : Copy.past_day(time, now)

      def self.coach(record) = Copy.first_name(record.coach_profile.user.name)

      def self.with_coach(name, coach) = "#{name} with #{Copy.first_name(coach.user.name)}"
      private_class_method :with_coach
    end
  end
end
