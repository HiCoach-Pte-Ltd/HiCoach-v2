module Student
  module App
    # Reporting a problem with one learner's place in a group class, in the app: a lesson's screen (DisagreementScreen)
    # and hicoach.app/home/classes/<place id>/disagree. id is the class's.
    class ClassDisagreementScreen < DisagreementScreen
      def self.done(place, user, notice:, now:)
        { notice: notice, group_class: ClassScreen.new(GroupClass.find(place.group_class_id), user, now: now).call }
      end

      private

      def top = ClassNoShowScreen.top(@lesson, @user, now: @now)
    end
  end
end
