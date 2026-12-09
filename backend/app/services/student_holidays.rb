# A student's holidays (spec, "Holiday periods", and "Student holidays", 9 Dec 2026): the dates a
# learner is away. No lesson is made in them, the lessons already made in them are cancelled, and
# the coach's time in those weeks is free again. A holiday the student sets covers every coach
# (coach_profile nil); one a coach sets for a student covers only that coach.
module StudentHolidays
  # Who the login can set a holiday for: themself, when they have lessons of their own, then their
  # children by name.
  def self.people(user)
    [ Learner.find_by(user_id: user.id), *Children.of(user) ].compact
  end

  # The holidays of the login's people that haven't ended, soonest first.
  def self.upcoming(user, now:)
    StudentHoliday.where(learner_id: people(user).map(&:id)).where("ends_on >= ?", now.in_time_zone.to_date)
                  .includes(:learner, coach_profile: :user).order(:starts_on, :created_at).to_a
  end

  # The holiday of one of the login's people that the login can remove or change (one the student
  # set, not a coach), or nil.
  def self.find(user, id)
    StudentHoliday.where(coach_profile_id: nil, learner_id: people(user).map(&:id)).find_by(id: id.to_s)
  end

  # Every coach the learner has a lesson, a weekly lesson or a class place with, in one fixed order.
  def self.coaches_of(learner)
    ids = Lesson.where(learner_id: learner.id).distinct.pluck(:coach_profile_id) |
          RecurringSeries.where(learner_id: learner.id).distinct.pluck(:coach_profile_id) |
          GroupClassPlace.where(learner_id: learner.id).joins(:group_class).distinct.pluck("group_classes.coach_profile_id")
    CoachProfile.where(id: ids).order(:id).to_a
  end

  # Which of these learners are away from this coach on that date: on a holiday of their own, or one
  # this coach set for them.
  def self.away_ids(learner_ids, coach_profile, date)
    StudentHoliday.where(learner_id: learner_ids)
                  .where("coach_profile_id IS NULL OR coach_profile_id = ?", coach_profile.id)
                  .where("starts_on <= :d AND ends_on >= :d", d: date).pluck(:learner_id)
  end
end
