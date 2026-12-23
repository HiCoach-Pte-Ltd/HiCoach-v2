module Student
  module App
    # Reporting that the coach didn't show up for one learner's place in a group class, in the app:
    # hicoach.app/home/classes/<place id>/no-show (ClassNoShowPage), with the parts of a lesson's (NoShowScreen).
    # id is the class's.
    class ClassNoShowScreen
      def initialize(place, user, now:)
        @place = place
        @user = user
        @now = now
        @page = ClassNoShowPage.new(place, user)
      end

      # Which class it is, whose place and which coach.
      def self.top(place, user, now:)
        group_class = place.group_class
        coach = group_class.coach_profile
        { id: group_class.id, when: "#{Words.day(group_class.starts_at, now)}, #{Copy.time(group_class.starts_at)}", about: Words.group_class(group_class),
          who: [ Words.who(place.learner, user), Copy.duration(group_class.duration_minutes) ].compact.join(", "),
          coach: { id: coach.id, slug: coach.slug, name: coach.user.name, first_name: Copy.first_name(coach.user.name), photo_url: coach.photo_link } }
      end

      def call
        { **self.class.top(@place, @user, now: @now),
          title: @page.title, intro_lines: @page.intro_lines, button: @page.button, back_label: @page.keep_label }
      end
    end
  end
end
