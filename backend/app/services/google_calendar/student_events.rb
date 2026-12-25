module GoogleCalendar
  # What goes into a student's (or parent's) "HiCoach" calendar (Joshua, 10 Dec 2026): the confirmed
  # lessons and open group classes they pay for, in the same weeks as a coach's. Named for the coach:
  #
  #   "[HiCoach] Tennis Lesson with Daniel"; a child's: "[HiCoach] Chloe's Tennis Lesson with Daniel";
  #   a lesson with its own title uses it: "[HiCoach] Chloe's Backhand clinic with Daniel", without
  #   the name when the title already has it: "[HiCoach] Chloe's backhand with Daniel".
  #   A group class: "[HiCoach] Tennis Group Class with Daniel", or "[HiCoach] Chloe and Alex's ..."
  #   for children's places.
  #
  # The description links to the lesson's page (or the class's) on hicoach.app. Unlike a coach's, an
  # event the student deletes stays deleted (GoogleCalendar::WriteLessons): their calendar is theirs.
  class StudentEvents < Events
    def initialize(user, from:, to:)
      super(nil, from: from, to: to)
      @user = user
    end

    def call
      (student_lessons + student_classes).index_by(&:key)
    end

    private

    def student_lessons
      Lesson.where(payer: @user, status: "confirmed").where("ends_at > ? AND starts_at < ?", @from, @to)
            .includes(:sport, :learner, :place, coach_profile: :user).map do |lesson|
        what = lesson.title.presence || "#{lesson.sport.name} Lesson"
        Draft.new(key: [ "Lesson", lesson.id ], summary: "#{PREFIX}#{whose([ lesson.learner ], what)}#{what} with #{coach_name(lesson)}",
                  location: location(lesson), description: student_about("lesson", WebAddress.url("home/lessons/#{lesson.id}")),
                  starts_at: lesson.starts_at, ends_at: lesson.ends_at)
      end
    end

    def student_classes
      places = GroupClassPlace.confirmed.where(payer: @user).joins(:group_class)
                              .where(group_classes: { status: "open" }).where("group_classes.ends_at > ? AND group_classes.starts_at < ?", @from, @to)
                              .includes(:learner, group_class: [ :sport, :place, :group_class_series, { coach_profile: :user } ])
      places.group_by(&:group_class).map do |group_class, mine|
        what = group_class.title.presence || "#{group_class.sport.name} Group Class"
        whose = whose(mine.sort_by(&:created_at).map(&:learner), what)
        Draft.new(key: [ "GroupClass", group_class.id ], summary: "#{PREFIX}#{whose}#{what} with #{coach_name(group_class)}",
                  location: location(group_class), description: student_about("class", group_class.url),
                  starts_at: group_class.starts_at, ends_at: group_class.ends_at)
      end
    end

    # "" for the student's own lesson, or a title that already names them; "Chloe's " for a child's;
    # "Chloe and Ethan's " for two.
    def whose(learners, what)
      names = learners.map { Family.first_name(_1.name, @user) }
      return "" if learners.all? { _1.user_id == @user.id } || names.all? { what.include?(_1) }

      "#{names.to_sentence(two_words_connector: ' and ', last_word_connector: ' and ')}'s "
    end

    def coach_name(record) = Copy.first_name(record.coach_profile.user.name)

    def student_about(what, url)
      "Booked with HiCoach. To move or cancel this #{what}, open it in HiCoach: #{url}\n\n" \
        "Deleting it here doesn't cancel the #{what}."
    end
  end
end
