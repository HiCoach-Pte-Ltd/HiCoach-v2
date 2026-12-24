# A student's holidays (spec, "Holiday periods", and "Student holidays", 9 Dec 2026): the dates a
# learner is away. No lesson is made in them, the lessons already made in them are cancelled, and
# the coach's time in those weeks is free again. A holiday the student sets covers every coach
# (coach_profile nil); one a coach sets for a student covers only that coach.
module StudentHolidays
  # Who the login can set a holiday for: themself, when they have lessons of their own, then their
  # children by name.
  def self.people(user)
    [ Learner.find_by(user_id: user.id), *Children.acting_for(user) ].compact
  end

  # Who is away, from the ids ticked: with one person to choose from, that person. Ids that aren't
  # the login's people are left out.
  def self.away(user, ids)
    list = people(user)
    return list if list.size == 1

    list.select { ids.include?(_1.id) }
  end

  # The holidays of the login's people that haven't ended, soonest first.
  def self.upcoming(user, now:)
    StudentHoliday.where(learner_id: people(user).map(&:id)).where("ends_on >= ?", now.in_time_zone.to_date)
                  .includes(:learner, coach_profile: :user).order(:starts_on, :created_at).to_a
  end

  # The holiday of one of the login's people, which the login can remove or change, or nil. That
  # includes one a coach set for them (Joshua, 9 Dec 2026).
  def self.find(user, id)
    StudentHoliday.where(learner_id: people(user).map(&:id)).find_by(id: id.to_s)
  end

  # A holiday this coach set for one of their students, or nil.
  def self.find_for_coach(coach_profile, id)
    StudentHoliday.where(coach_profile_id: coach_profile.id).includes(learner: :user).find_by(id: id.to_s)
  end

  # The holidays this coach set that haven't ended, soonest first.
  def self.set_by_coach(coach_profile, now:)
    StudentHoliday.where(coach_profile_id: coach_profile.id).where("ends_on >= ?", now.in_time_zone.to_date)
                  .includes(:learner).order(:starts_on, :created_at).to_a
  end

  # The learner, when the coach has had a lesson, a weekly lesson or a class place with them.
  def self.student_of(coach_profile, learner_id)
    learner = Learner.find_by(id: learner_id.to_s)
    learner if learner && coaches_of(learner).include?(coach_profile)
  end

  # Who hears about a holiday a coach sets for a learner (Joshua, 9 Dec 2026): the learner's own
  # login, or every parent of a child (Lisa and Tom), in one fixed order. As for Children.acting_for,
  # whoever pays is a parent of a child nobody is linked to yet; one another parent removed is not.
  def self.told(learner)
    ids = if learner.user_id then [ learner.user_id ]
    else
      GuardianLink.where(learner_id: learner.id).pluck(:parent_id).presence ||
        CoachStudent.where(learner_id: learner.id).pluck(:payer_id) | Lesson.where(learner_id: learner.id).distinct.pluck(:payer_id) |
        RecurringSeries.where(learner_id: learner.id).distinct.pluck(:payer_id)
    end
    User.where(id: ids.compact).order(:id).to_a
  end

  # Who hears about one lesson, or one place in a class: the same, and for a child whoever pays for it, who keeps
  # it after another parent removed them.
  def self.told_of(lesson)
    told(lesson.learner) | (lesson.learner.user_id ? [] : [ lesson.payer ].compact)
  end

  # The same about a lesson or a place in a class that is reported or disagreed about. For a place, whoever pays for it and
  # whoever paid the month that covers it always hear: it is about their money.
  def self.told_about(subject)
    told_of(subject) | (subject.is_a?(GroupClassPlace) ? [ subject.payer, subject.month_payer ].compact : [])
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

  # Of these dates, the ones the learner isn't away from this coach on, for the times a page suggests: a day they are
  # away can still be picked, but isn't put first.
  def self.at_home(dates, learner, coach_profile)
    away = StudentHoliday.where(learner: learner, coach_profile: [ nil, coach_profile ]).pluck(:starts_on, :ends_on)
    dates.reject { |date| away.any? { |from, to| date.between?(from, to) } }
  end
end
