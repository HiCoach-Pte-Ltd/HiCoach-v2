# Tells a child's other parents that a lesson of the child is booked, moved, cancelled or in another place (questions
# Q28 and P28, wait for Joshua): the parents who neither did it nor heard of it already as the one who pays. Whoever
# brings the child then knows where and when, whichever parent booked.
#
# One notice (child_lesson_changed) for each thing done: a weekly lesson, "this and all later" and a holiday are one.
# It says no amount, because the parent it is for doesn't pay, and is never emailed. Only parents linked to the child
# now hear of it, so not one another parent removed. Group classes are not told.
module OtherParents
  # What the notice says happened. back: a coach's holiday was taken away, and the lessons are on again.
  CHANGES = %w[booked moved cancelled back place].freeze

  # A child's lessons with one coach that one parent pays for, by their times.
  Child = Data.define(:learner, :payer, :coach, :times)

  # children: what it is about, a Child each. by: who did it, when a
  # parent did. told: whoever hears of it another way. data: what the words need besides (Push::Words#child_lesson_changed).
  def self.tell(change, children, by: nil, told: [], lesson: nil, series: nil, **data)
    heard = [ by, *told ].compact.map(&:id)
    mine = Hash.new { |hash, id| hash[id] = [] }
    children.each { |child| (ids(child.learner) - heard - [ child.payer&.id ]).each { mine[_1] << child } }
    User.where(id: mine.keys).order(:id).each do |parent|
      Notify.record(user: parent, kind: "child_lesson_changed", lesson: lesson, series: series,
                    data: { change: change, children: said(mine[parent.id]) }.merge(data.compact))
    end
  end

  # The same about one lesson, or a lesson and the later ones with it.
  def self.tell_of(change, lesson, times: [ lesson.starts_at ], **)
    child = Child.new(learner: lesson.learner, payer: lesson.payer, coach: lesson.coach_profile, times: times)
    tell(change, [ child ], lesson: lesson, series: lesson.recurring_series, **)
  end

  # The parents of a child besides the one who pays, for a notice that both read (Admin::ChangeLesson).
  def self.of(lesson) = User.where(id: ids(lesson.learner) - [ lesson.payer_id ]).order(:id).to_a

  # A learner with a login of their own is no child here (Family.child_ids).
  def self.ids(learner)
    learner.nil? || learner.user_id ? [] : GuardianLink.where(learner_id: learner.id).pluck(:parent_id)
  end

  def self.said(children)
    children.group_by { [ _1.learner, _1.coach ] }.map do |(learner, coach), mine|
      { name: learner.name, coach: coach.user.name, times: mine.flat_map(&:times).uniq.sort.map { _1.in_time_zone.iso8601 } }
    end
  end
  private_class_method :ids, :said
end
