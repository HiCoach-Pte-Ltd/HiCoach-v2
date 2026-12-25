# Whose lessons a login sees and can change on the student's pages (spec, "Parents and children",
# 9 Dec 2026): everything it pays for, and every lesson, weekly lesson and class place of a child
# it is a parent of. Lisa and Tom are both parents of Chloe: each sees all of Chloe's lessons,
# including the ones the other booked, and can cancel or move any of them. The parent who booked a
# lesson still pays for it, and is told when the other parent changes it (lesson_changed_by_parent).
module Family
  # Another parent removed the login as the child's parent, after the page or screen found the lesson for them and
  # before their change had the coach's lock. The message is for them. ArgumentError, as for a login that never had
  # the lesson: no page or screen gets that far with one.
  class NotTheirs < ArgumentError
    def code = "not_parent"
  end

  # What tell_payer says happened.
  CHANGES = %w[cancelled asked_to_move accepted_move declined_move took_back asked_for_another_time].freeze

  # The children the login is a parent of: learners with no login of their own.
  def self.child_ids(user)
    GuardianLink.where(parent_id: user.id).joins(:learner).where(learners: { user_id: nil }).pluck(:learner_id)
  end

  def self.lessons(user) = Lesson.where(payer_id: user.id).or(Lesson.where(learner_id: child_ids(user)))
  def self.series(user) = RecurringSeries.where(payer_id: user.id).or(RecurringSeries.where(learner_id: child_ids(user)))
  def self.places(user) = GroupClassPlace.where(payer_id: user.id).or(GroupClassPlace.where(learner_id: child_ids(user)))
  # Their places in line on waiting lists.
  def self.waits(user) = GroupClassWait.where(payer_id: user.id).or(GroupClassWait.where(learner_id: child_ids(user)))
  def self.members(user) = GroupClassMember.where(payer_id: user.id).or(GroupClassMember.where(learner_id: child_ids(user)))

  # Whether the login may see and change this lesson, weekly lesson or class place.
  def self.member?(user, record)
    record.payer_id == user.id || child_ids(user).include?(record.learner_id)
  end

  # For a change to one, inside the coach's lock and after a reload: who the parents are is read afresh there.
  def self.member!(user, record)
    raise NotTheirs, Copy.not_parent(record.learner.name) unless member?(user, record)
  end

  # What words to the login call one of its family: the first name, "Chloe". The whole name when the login or another
  # of its children has the same first word in theirs: with "Tan Wei Ming" and "Tan Wei Ling", "Tan's lesson" could be
  # either's.
  def self.first_name(name, user)
    first = Copy.first_name(name)
    others = [ user.name, *child_names(user) ] - [ name ]
    others.any? { Copy.first_name(_1) == first } ? name : first
  end

  # Whether a notice that kept only the name is about the login itself. Not when a child of theirs has the same name:
  # it is then said by name, which is right for either.
  def self.own_name?(name, user) = name == user.name && child_names(user).exclude?(name)

  # Read once for each login loaded, as a page of notices asks for every row (NoticeList::PRELOAD).
  def self.child_names(user) = user.guardian_links.map(&:learner).reject(&:user_id).map(&:name)
  private_class_method :child_names

  # The other parent, who pays for it, when the login doesn't; nil when the login pays.
  def self.payer_for(user, record)
    record.payer if record.payer_id && record.payer_id != user.id
  end

  # Who is told what became of a booking the coach hadn't answered: the one who pays, and the parent who asked
  # for another time for a skipped week, while they are still a parent.
  def self.told_of_answer(lesson)
    asker = asker(lesson)
    [ lesson.payer, (asker if asker && member?(asker, lesson)) ].compact.uniq
  end

  # Who asked for a booking: the one who pays, or the parent who asked for another time for a skipped week.
  def self.asker(lesson)
    (lesson.events.find_by(kind: "made")&.user if lesson.make_up_series_id) || lesson.payer
  end

  # Tells the parent who pays that another parent changed their lesson or weekly request. Nothing
  # when the one who pays did it themself, or the coach did. change: one of CHANGES.
  def self.tell_payer(record, by:, change:, data: {})
    payer = record.payer
    return if payer.nil? || payer.id == by.id || by.id == record.coach_profile.user_id

    lesson = record if record.is_a?(Lesson)
    starts_at = lesson ? lesson.starts_at : record.first_starts_at
    Notify.record(user: payer, kind: "lesson_changed_by_parent", lesson: lesson, series: lesson ? lesson.recurring_series : record,
                  data: { starts_at: starts_at.in_time_zone.iso8601 }.merge(data)
                                                                     .merge(change: change, parent_name: by.name,
                                                                            learner_name: record.learner.name))
  end
end
