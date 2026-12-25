module Coach
  # Home's "Your students" card (docs/requirements.md, "Coach Home, lesson cards and earnings data,
  # 8 Dec 2026"): the top students by what the coach earned from their lessons this month, and the
  # lines the coach can act on. nil when there is nothing to show, so Home draws no card.
  class HomeStudents
    # The top five (Joshua, 9 Dec 2026: "also have the next 2 top so top 5").
    TOP = 5

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
      @to_contact = StudentsToContact.new(coach_profile, now: @now)
    end

    def call
      top = top_students
      lines = [ finishing_line, quiet_line ].compact
      return nil if top.empty? && lines.empty?
      { heading: "Top by earnings in #{@now.strftime("%B")}", top: top, lines: lines }
    end

    private

    # This calendar month's earnings (Singapore, after HiCoach's fee) for each student, as
    # StudentEarnings counts them: the highest first, the same amount by name.
    # Two of the same name also say when their last lesson was (note).
    def top_students
      month_start = @now.beginning_of_month
      totals = StudentEarnings.new(@coach).by_learner(range: month_start...(month_start + 1.month))
      names = Learner.where(id: totals.keys).pluck(:id, :name).to_h
      rows = totals.select { |_id, cents| cents.positive? }
                   .sort_by { |id, cents| [ -cents, names[id], id ] }.first(TOP)
                   .map { |id, cents| { learner_id: id, name: names[id], earned_cents: cents } }
      SameName.in_ranking(rows, @coach, now: @now)
    end

    def finishing_line
      count = @to_contact.finishing_packages.size
      return nil if count.zero?
      count == 1 ? "1 package about to finish" : "#{count} packages about to finish"
    end

    def quiet_line
      count = @to_contact.quiet_learner_ids.size
      return nil if count.zero?
      count == 1 ? "1 student hasn't booked in #{StudentsToContact::QUIET_DAYS} days" : "#{count} students haven't booked in #{StudentsToContact::QUIET_DAYS} days"
    end
  end
end
