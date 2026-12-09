module StudentHolidays
  # The student sets a holiday (spec, "Holiday periods" and "Student holidays", 9 Dec 2026), after
  # the review (Plan, which refuses as this does). One StudentHoliday for each learner who is away,
  # covering every coach.
  #
  # Every coach the holiday touches is locked first, in one order. Then each week of an active
  # weekly lesson in the dates is skipped (Series::SkipWeek, reason student_holiday: its lesson,
  # when made, is cancelled; a week not made yet is never made and holds the coach's time no
  # longer); every other booked lesson in the dates is cancelled the same way. These are the
  # student's cancellations: free before the coach's cancellation window closes, charged inside it,
  # and no penalty point for the coach. Bookings in the dates that wait for the coach are taken
  # back, and places in group classes in the dates are given up. Each coach is told once
  # (student_holiday_set), and so is a parent who pays for a lesson another parent's holiday cancels.
  class Set
    # The plan that was applied, for what the page says afterwards.
    attr_reader :plan

    def initialize(user, learners:, starts_on:, ends_on:, now:)
      @user = user
      @learners = learners
      @starts_on = starts_on
      @ends_on = ends_on
      @now = now
    end

    # The holidays set, one for each learner.
    def call
      ActiveRecord::Base.transaction do
        first = build_plan
        first.validate!
        # A transaction-level lock: each is held until the holiday is set.
        first.coaches.each { |coach| CoachLock.with(coach) { coach } }

        @plan = build_plan
        coaches = @plan.coaches
        @plan.resumes
        holidays = @learners.to_h { [ _1.id, StudentHoliday.create!(learner: _1, starts_on: @starts_on, ends_on: @ends_on, set_by: @user) ] }
        @plan.items.each { skip_or_cancel(_1, holidays.fetch(_1.learner.id)) }
        @plan.bookings.each { ::Requests::TakeBack.new(@user, _1, now: @now).call }
        @plan.places.each { _1.update!(status: "cancelled", cancelled_at: @now) }
        coaches.each { |coach| tell(coach.user, coach: coach) }
        other_payers.each { |payer| tell(payer, payer: payer) }
        holidays.values
      end
    end

    private

    def build_plan = Plan.new(@user, learners: @learners, starts_on: @starts_on, ends_on: @ends_on, now: @now)

    # A week of a weekly lesson goes through SkipWeek, which cancels its lesson; a lesson with no
    # weekly lesson behind it cancels the same way, so the rules are one.
    def skip_or_cancel(item, holiday)
      if item.series
        Series::SkipWeek.call(item.series, usual_starts_at: item.usual_starts_at, reason: "student_holiday",
                                           student_holiday: holiday, by: @user, tell: false, now: @now)
      elsif item.lesson.reload.status == "confirmed"
        Series::SkipWeek.cancel(item.lesson, holiday: nil, student_holiday: holiday, by: @user, now: @now)
      end
    end

    # The parents who pay for something the holiday cancels, when another parent set it.
    def other_payers
      (@plan.items.map(&:payer) + @plan.places.map(&:payer)).compact.uniq.reject { _1.id == @user.id }
    end

    # One notification for each coach, with what the holiday changes with them; and one for a
    # parent who pays, with what it changes of theirs.
    def tell(user, coach: nil, payer: nil)
      items = @plan.items.select { coach ? _1.coach == coach : _1.payer == payer }
      places = @plan.places.select { coach ? _1.group_class.coach_profile == coach : _1.payer == payer }
      bookings = coach ? @plan.bookings.select { _1.coach_profile == coach } : []
      names = (items.map(&:learner) + places.map(&:learner) + bookings.map(&:learner)).uniq.map(&:name)
      Notify.record(user: user, kind: "student_holiday_set", data: {
        starts_on: @starts_on.iso8601, ends_on: @ends_on.iso8601, set_by_name: @user.name, learner_names: names,
        lessons: items.select(&:lesson).map { lesson_entry(_1) },
        skipped_dates: items.reject(&:lesson).map { _1.starts_at.in_time_zone.to_date.iso8601 }.uniq,
        classes: places.map { class_entry(_1) }
      })
    end

    def lesson_entry(item)
      { starts_at: iso(item.starts_at), ends_at: iso(item.ends_at), learner_name: item.learner.name, charged: item.decision.charged }
    end

    def class_entry(place)
      group_class = place.group_class
      { group_class_id: group_class.id, title: group_class.shown_title, starts_at: iso(group_class.starts_at), learner_name: place.learner.name }
    end

    def iso(time) = time.in_time_zone.iso8601
  end
end
