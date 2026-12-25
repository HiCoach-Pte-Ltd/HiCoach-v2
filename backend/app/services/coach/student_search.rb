module Coach
  # Who a lesson link can be for (spec, "New students"): the coach's students, found by the student's or
  # the paying parent's name (design New-lesson: "Lisa Moh", "Parent of Chloe"). With no query, all of
  # them. Shown by the payer's name, with the child named for a parent; sorted by that name. With
  # payer_id, only the students that person books for: the form opened from their chat, which must
  # never lose them to the limit. Someone whose account is closed or switched off isn't here, as a lesson
  # sent to them is refused (Identity::Access.check_student!). With for_lesson, New lesson's list, neither is a
  # parent another parent removed, for that child (Children.acting); a package can still be sent to them. A child whose birth year is known carries the age they reach this
  # year, learner_age "9 this year" (spec, "Parents and children", 9 Dec 2026). Two with the same name say when their last
  # lesson was (SameName). more: whether there are others than the ones listed.
  class StudentSearch
    LIMIT = 50

    def initialize(coach_profile, query:, payer_id: nil, for_lesson: false, now: Time.current)
      @coach = coach_profile
      @query = query.to_s.squish.downcase
      @payer_id = payer_id.to_s.presence
      @for_lesson = for_lesson
      @now = now
    end

    def call
      pairs = @coach.coach_students.includes(:payer, learner: :user).reject { Identity::Access.student_shut?(_1) }
      pairs = Children.acting(pairs) if @for_lesson
      pairs = pairs.select { _1.payer_id.to_s == @payer_id } if @payer_id
      pairs = pairs.select { |pair| [ pair.learner.name, pair.payer.name ].any? { _1.downcase.include?(@query) } } if @query.present?
      rows = SameName.tell_apart(pairs.map { entry(_1) }, @coach, by: :learner_id, now: @now) { _1.values_at(:name, :learner_name, :for_child) }
      { students: rows.sort_by { [ _1[:name].downcase, _1[:learner_name].downcase ] }.first(LIMIT), more: rows.size > LIMIT }
    end

    private

    def entry(pair)
      parent = pair.learner.user_id != pair.payer_id
      { learner_id: pair.learner_id, payer_id: pair.payer_id, name: pair.payer.name, learner_name: pair.learner.name,
        learner_age: Copy.learner_age(pair.learner, @now),
        line: ("Parent of #{Copy.first_name(pair.learner.name)}" if parent), for_child: parent }
    end
  end
end
