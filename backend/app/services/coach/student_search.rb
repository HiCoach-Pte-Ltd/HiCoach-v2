module Coach
  # Who a lesson link can be for (spec, "New students"): the coach's students, found by the student's or
  # the paying parent's name (design New-lesson: "Lisa Moh", "Parent of Chloe"). With no query, all of
  # them. Shown by the payer's name, with the child named for a parent; sorted by that name. With
  # payer_id, only the students that person books for: the form opened from their chat, which must
  # never lose them to the limit.
  class StudentSearch
    LIMIT = 50

    def initialize(coach_profile, query:, payer_id: nil)
      @coach = coach_profile
      @query = query.to_s.squish.downcase
      @payer_id = payer_id.to_s.presence
    end

    def call
      pairs = @coach.coach_students.includes(:learner, :payer).to_a
      pairs = pairs.select { _1.payer_id.to_s == @payer_id } if @payer_id
      pairs = pairs.select { |pair| [ pair.learner.name, pair.payer.name ].any? { _1.downcase.include?(@query) } } if @query.present?
      { students: pairs.map { entry(_1) }.sort_by { [ _1[:name].downcase, _1[:learner_name].downcase ] }.first(LIMIT) }
    end

    private

    def entry(pair)
      parent = pair.learner.user_id != pair.payer_id
      { learner_id: pair.learner_id, payer_id: pair.payer_id, name: pair.payer.name, learner_name: pair.learner.name,
        line: ("Parent of #{Copy.first_name(pair.learner.name)}" if parent), for_child: parent }
    end
  end
end
