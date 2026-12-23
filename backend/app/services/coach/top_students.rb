module Coach
  # "Your top students" on the "Earnings" screen, over the period chosen, three ways (spec, "Earnings
  # dashboard"): by what they earned the coach, by how many of their lessons they cancelled, and by
  # how fast they finish a package. Up to 5 each.
  class TopStudents
    TOP = 5
    # A student needs this many booked lessons to be ranked by cancellations.
    ENOUGH_LESSONS = 5
    # How many packages still going are described under the finished ones.
    GOING = 3

    def initialize(coach_profile, range:, now:)
      @coach = coach_profile
      @range = range
      @now = now.in_time_zone
    end

    def call = { earnings: earnings, cancelled: cancelled, packages: packages }

    private

    # rows: {name, cents, line, percent}, the highest first; everyone_else: {cents, line, percent} for
    # the rest, or nil. percent is the share of what all students earned the coach, a whole number.
    def earnings
      totals = StudentEarnings.new(@coach).by_learner(range: @range).select { |_, cents| cents.positive? }
      names = names_of(totals.keys)
      ranked = totals.sort_by { |id, cents| [ -cents, names[id], id ] }
      share = ->(cents) { { cents: cents, line: Copy.money(cents), percent: (cents * 100.0 / totals.values.sum).round } }
      rest = ranked.drop(TOP).sum { |_, cents| cents }
      { rows: ranked.first(TOP).map { |id, cents| { name: names[id], **share[cents] } }, everyone_else: (share[rest] if rest.positive?) }
    end

    # rows: {name, line "3 of 8, 1 late", percent}, the highest share first. Weather and the
    # student's holidays aren't counted against them.
    def cancelled
      booked = booked_lessons.group_by(&:learner_id).select { |_, lessons| lessons.size >= ENOUGH_LESSONS }
      names = names_of(booked.keys)
      rows = booked.map do |id, lessons|
        by_student = lessons.filter_map(&:cancellation).select { _1.reason == "student" }
        late = by_student.count(&:late?)
        { name: names[id], line: "#{by_student.size} of #{lessons.size}#{", #{late} late" if late.positive?}",
          percent: (by_student.size * 100.0 / lessons.size).round }
      end
      { rows: rows.sort_by { [ -_1[:percent], _1[:name] ] }.first(TOP), note: "Students with #{ENOUGH_LESSONS} booked lessons or more" }
    end

    # The period's lessons that were agreed, whatever came of them. Those over in the old app are left out,
    # the ones that went ahead too, so that the share stays fair.
    def booked_lessons
      lessons = Lesson.where(coach_profile: @coach, status: %w[confirmed completed cancelled], starts_at: @range).includes(:cancellation).to_a
      never_booked = LostLessons.never_booked_ids(lessons.select { _1.status == "cancelled" })
      over_in_v1 = LostLessons.over_in_v1_ids(lessons)
      lessons.reject { never_booked.include?(_1.id) || over_in_v1.include?(_1.id) || LostLessons::NEVER_BOOKED.include?(_1.cancellation&.reason) }
    end

    # rows: {name, line "38 days", days}, the quickest first: the days from buying a package to the
    # lesson that used the last of it, averaged over the packages finished in the period. lines: how
    # far the students still on a package are, "Alex: 6 of 10 hours in 5 weeks".
    def packages
      batches = use.batches
      learners = StudentEarnings.new(@coach).learners_of(batches.map(&:package_purchase))
      names = names_of(learners.values)
      named = batches.filter_map { |batch| [ names[learners[batch.package_purchase_id]], batch ] if learners[batch.package_purchase_id] }
      finished, going = named.partition { |_, batch| use.finished?(batch) }
      { rows: finished_rows(finished), lines: going_lines(going) }
    end

    def finished_rows(named)
      rows = named.select { |_, batch| @range.cover?(last_used_at(batch)) }.group_by(&:first).map do |name, list|
        days = list.map { |_, batch| [ (last_used_at(batch).to_date - bought_on(batch)).to_i, 1 ].max }
        average = (days.sum.to_f / days.size).round
        { name: name, line: average == 1 ? "1 day" : "#{average} days", days: average }
      end
      rows.sort_by { [ _1[:days], _1[:name] ] }.first(TOP)
    end

    # The newest packages that have been started and haven't expired.
    def going_lines(named)
      open = named.select { |_, batch| used_minutes(batch).positive? && batch.expires_on >= @now.to_date }
      open.sort_by { |_, batch| bought_on(batch) }.last(GOING).reverse.map do |name, batch|
        weeks = [ ((@now.to_date - bought_on(batch)).to_i / 7.0).ceil, 1 ].max
        "#{Copy.first_name(name).upcase_first}: #{hours(used_minutes(batch))} of #{hours(batch.minutes)} hours in #{weeks} #{weeks == 1 ? 'week' : 'weeks'}"
      end
    end

    def use = @use ||= PackageUse.new(@coach)
    def used_minutes(batch) = use.used_minutes(batch)
    def last_used_at(batch) = use.last_used_at(batch)
    def bought_on(batch) = PackageUse.bought_on(batch)
    def hours(minutes) = TaughtTime.hours(minutes)
    def names_of(ids) = Learner.where(id: ids).pluck(:id, :name).to_h
  end
end
