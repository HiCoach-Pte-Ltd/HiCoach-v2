module Coach
  # "New and returning students" on Stats (spec, "Earnings dashboard"): the students who had a lesson in
  # the period, new when it was their first with the coach; and how many packages finished in it were
  # followed by another within 30 days. Group classes aren't counted, and note says so to a coach who taught one.
  class StudentMix
    AGAIN_WITHIN = 30.days

    def initialize(coach_profile, period:, now:)
      @coach = coach_profile
      @period = period
      @now = now
    end

    # {new, returning, note: "Lessons only. ..."|nil, packages: {label, line: "3 of 4", note}|nil}, or nil when there is nothing to show.
    # Over all time every student is new once, so the split says nothing and new and returning are 0.
    def call
      first = @period.key == "all" ? {} : taught.where(starts_at: ..@period.range.end).group(:learner_id).minimum(:starts_at)
      here = first.empty? ? [] : taught.where(starts_at: @period.range).distinct.pluck(:learner_id)
      fresh = here.count { @period.range.cover?(first.fetch(_1)) }
      again = packages
      { new: fresh, returning: here.size - fresh, note: (classes_note if here.any?), packages: again } if here.any? || again
    end

    private

    def classes_note
      "Lessons only: students in your group classes aren't counted here." if @coach.group_classes.where(status: "open", starts_at: @period.range, ends_at: ..@now)
                                                                                  .where(id: GroupClassPlace.confirmed.select(:group_class_id)).exists?
    end

    def taught = Lesson.where(coach_profile: @coach, status: %w[confirmed completed], ends_at: ..@now)

    # A package finished less than 30 days ago with none bought since isn't counted yet.
    def packages
      use = PackageUse.new(@coach)
      batches = use.batches
      bought = batches.group_by { _1.package_purchase.payer_id }.transform_values { |list| list.map { bought_at(_1) } }
      finished = batches.select { use.finished?(_1) && @period.range.cover?(use.last_used_at(_1)) }
      answers = finished.filter_map do |batch|
        until_then = use.last_used_at(batch) + AGAIN_WITHIN
        again = bought.fetch(batch.package_purchase.payer_id).any? { _1 > bought_at(batch) && _1 <= until_then }
        again ? :again : (:not_again if until_then < @now)
      end
      return if answers.empty?

      { label: "Packages bought again", line: "#{answers.count(:again)} of #{answers.size}", note: "Within 30 days of finishing the last one" }
    end

    def bought_at(batch) = batch.package_purchase.paid_at || batch.added_at
  end
end
