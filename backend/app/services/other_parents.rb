# Tells a child's other parents that a lesson of the child is booked, moved, cancelled or in another place (questions
# Q28 and P28, wait for Joshua): the parents who neither did it nor heard of it already as the one who pays. Whoever
# brings the child then knows where and when, whichever parent booked.
#
# One notice (child_lesson_changed) for each thing done: a weekly lesson, "this and all later" and a holiday are one.
# It says no amount, because the parent it is for doesn't pay, and is never emailed. Only parents linked to the child
# now hear of it, so not one another parent removed. A place in a group class is told the same way (tell_of_class).
module OtherParents
  # What the notice says happened. back: a coach's holiday was taken away, and the lessons are on again.
  CHANGES = %w[booked moved cancelled back place].freeze

  # A child's lessons with one coach that one parent pays for, by their times. title: the group class's, for a place in one.
  Child = Data.define(:learner, :payer, :coach, :times, :title) do
    def initialize(title: nil, **) = super
  end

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

  # A place in one group class, as a Child.
  def self.place(group_class, learner:, payer:)
    Child.new(learner: learner, payer: payer, coach: group_class.coach_profile, times: [ group_class.starts_at ], title: group_class.shown_title)
  end

  # The same about places in group classes: children from `place`. group_class: the one the notice opens.
  def self.tell_of_class(change, group_class, children, **) = tell(change, children, group_class_id: group_class.id, **)

  # The parents of a child besides the one who pays, for a notice that both read (Admin::ChangeLesson).
  def self.of(lesson) = User.where(id: ids(lesson.learner) - [ lesson.payer_id ]).order(:id).to_a

  # A learner with a login of their own is no child here (Family.child_ids).
  def self.ids(learner)
    learner.nil? || learner.user_id ? [] : GuardianLink.where(learner_id: learner.id).pluck(:parent_id)
  end

  def self.said(children)
    children.group_by { [ _1.learner, _1.coach, _1.title ] }.map do |(learner, coach, title), mine|
      { name: learner.name, coach: coach.user.name, times: mine.flat_map(&:times).uniq.sort.map { _1.in_time_zone.iso8601 }, title: title }.compact
    end
  end
  private_class_method :ids, :said
end
