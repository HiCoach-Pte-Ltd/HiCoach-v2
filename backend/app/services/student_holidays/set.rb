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
        holidays = @learners.to_h { [ _1.id, new_holiday(_1) ] }
        Set.apply(@plan, holidays, by: @user, now: @now)
        coaches.each { |coach| tell(coach.user, coach: coach) }
        Set.other_payers(@plan, @user).each { |payer| tell(payer, payer: payer) }
        holidays.values
      end
    end

    # Does what a plan (read before anything changes) plans. holidays: the StudentHoliday of each
    # learner, by learner id. Tells no one: the caller does. Change uses it for the days a change of
    # dates adds. Run it with the plan's coaches locked.
    def self.apply(plan, holidays, by:, now:)
      plan.items.each do |item|
        holiday = holidays.fetch(item.learner.id)
        # A week of a weekly lesson goes through SkipWeek, which cancels its lesson; a lesson with
        # no weekly lesson behind it cancels the same way, so the rules are one.
        if item.series
          Series::SkipWeek.call(item.series, usual_starts_at: item.usual_starts_at, reason: "student_holiday",
                                             student_holiday: holiday, by: by, tell: false, now: now)
        elsif item.lesson.reload.status == "confirmed"
          Series::SkipWeek.cancel(item.lesson, holiday: nil, student_holiday: holiday, by: by, now: now)
        end
      end
      plan.bookings.each { ::Requests::TakeBack.new(by, _1, now: now).call }
      plan.places.each { _1.update!(status: "cancelled", cancelled_at: now) }
    end

    # The parents who pay for something the plan cancels, when another parent set it.
    def self.other_payers(plan, by)
      (plan.items.map(&:payer) + plan.places.map(&:payer)).compact.uniq.reject { _1.id == by.id }
    end

    # What a plan changes with one coach, or of one payer's, for their notification: who is away,
    # the lessons cancelled, the weeks with no lesson made yet, and the class places given up.
    def self.changes(plan, coach: nil, payer: nil)
      items = plan.items.select { coach ? _1.coach == coach : _1.payer == payer }
      places = plan.places.select { coach ? _1.group_class.coach_profile == coach : _1.payer == payer }
      bookings = coach ? plan.bookings.select { _1.coach_profile == coach } : []
      { learner_names: (items.map(&:learner) + places.map(&:learner) + bookings.map(&:learner)).uniq.map(&:name),
        lessons: items.select(&:lesson).map do |item|
          { starts_at: item.starts_at.in_time_zone.iso8601, ends_at: item.ends_at.in_time_zone.iso8601,
            learner_name: item.learner.name, charged: item.decision.charged }
        end,
        skipped_dates: items.reject(&:lesson).map { _1.starts_at.in_time_zone.to_date.iso8601 }.uniq,
        classes: places.map do |place|
          group_class = place.group_class
          { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
            learner_name: place.learner.name }
        end }
    end

    private

    def build_plan = Plan.new(@user, learners: @learners, starts_on: @starts_on, ends_on: @ends_on, now: @now)

    # Set at the moment its changes are made: a class place it gives up is never earlier than the
    # holiday (Change knows the places a holiday gave up by that).
    def new_holiday(learner)
      StudentHoliday.create!(learner: learner, starts_on: @starts_on, ends_on: @ends_on, set_by: @user, created_at: @now)
    end

    # One notification for each coach, with what the holiday changes with them; and one for a
    # parent who pays, with what it changes of theirs.
    def tell(user, coach: nil, payer: nil)
      Notify.record(user: user, kind: "student_holiday_set",
                    data: { starts_on: @starts_on.iso8601, ends_on: @ends_on.iso8601, set_by_name: @user.name }
                            .merge(Set.changes(@plan, coach: coach, payer: payer)))
    end
  end
end
