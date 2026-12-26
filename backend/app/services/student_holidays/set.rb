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
  # back, and places in group classes in the dates are given up (charged when that is late, as
  # leaving is: GroupClasses::LateCancel). Each coach is told once
  # (student_holiday_set), and so is a parent who pays for a lesson another parent's holiday cancels.
  #
  # A coach sets a holiday for one student (coach:, spec "A coach's holiday for one student", Joshua,
  # 9 Dec 2026) by the same rules, for what is with that coach only. With waive: true each lesson
  # cancelled inside the coach's window is waived as the Waive button does (charged, and the whole
  # lesson back as credit), and a class place given up late is free. The student's login, or every
  # parent of a child, is told (student_holiday_set, with waived), and so is a parent who pays and is neither.
  class Set
    # The plan that was applied, for what the page says afterwards.
    attr_reader :plan

    # shown: Plan#shown as the review gave it; nil from an older app, and then nothing is compared.
    def initialize(user, learners:, starts_on:, ends_on:, now:, coach: nil, waive: false, shown: nil)
      @user = user
      @learners = learners
      @starts_on = starts_on
      @ends_on = ends_on
      @now = now
      @coach = coach
      @waive = coach.present? && waive
      @shown = shown
    end

    # The holidays set, one for each learner.
    def call
      ActiveRecord::Base.transaction do
        first = build_plan
        first.validate!
        # A transaction-level lock: each is held until the holiday is set.
        first.coaches.each { |coach| CoachLock.with(coach) { coach } }
        # The learners too, so two requests for the same person take turns even with no coach to lock
        # (nothing booked in the dates), and the second is refused below. A child removed since isn't found.
        Learner.order(:id).lock.find(@learners.map(&:id))

        @plan = build_plan
        # Again inside the locks: a holiday set meanwhile by the same request sent twice shares these days.
        @plan.validate!
        Shown.check!(@shown, @plan.shown, Copy.refusal("holiday_does_other"))
        coaches = @plan.coaches
        @plan.resumes
        holidays = @learners.to_h { [ _1.id, new_holiday(_1) ] }
        Set.apply(@plan, holidays, by: @user, now: @now, waive: @waive)
        if @coach
          family = Set.family(@plan)
          Set.told_by_coach(@plan).each { |user| family.include?(user) ? tell(user, coach: @coach) : tell(user, payer: user) }
        else
          coaches.each { |coach| tell(coach.user, coach: coach) }
          payers = Set.other_payers(@plan, @user)
          payers.each { |payer| tell(payer, payer: payer) }
          OtherParents.tell("cancelled", Set.children(@plan), by: @user, told: payers)
        end
        holidays.values
      end
    end

    # Does what a plan (read before anything changes) plans. holidays: the StudentHoliday of each
    # learner, by learner id. Tells no one: the caller does. Change uses it for the days a change of
    # dates adds. Run it with the plan's coaches locked. waive: waive each charged cancellation; a class
    # place given up late is then free, as a class gives no credit.
    def self.apply(plan, holidays, by:, now:, waive: false)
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
      plan.places.each { _1.assign_attributes(given_up_by: by, for_holiday: true) }
      GroupClasses::GiveUp.call(plan.places, now: now, free: waive)
      waive_all(plan, by: by, now: now) if waive
    end

    # Gives the whole lesson back as credit on each charged cancellation, as Waivers::Set does with
    # its largest step; the holiday's own notification says so, so nothing else is sent.
    def self.waive_all(plan, by:, now:)
      plan.items.select { _1.lesson && _1.decision.charged }.each do |item|
        cancellation = Cancellation.find_by(lesson_id: item.lesson.id)
        # Also when the card's money is already lost: the notification says it is waived.
        next unless cancellation&.waivable_max_minutes&.positive?

        cancellation.update!(waived_minutes: cancellation.waiver_steps.max, waived_at: now, waived_by: by)
      end
    end

    # Who hears about a coach's holiday for a student: the student's login or every parent of a
    # child, and a parent who pays for something it cancels and is neither, who hears only of that.
    def self.told_by_coach(plan)
      (family(plan) + plan.items.map(&:payer) + plan.places.map(&:payer)).compact.uniq
    end

    # The lessons, weeks and class places a plan cancels, for the children's other parents.
    def self.children(plan)
      plan.items.map { OtherParents::Child.new(learner: _1.learner, payer: _1.payer, coach: _1.coach, times: [ _1.starts_at ]) } +
        plan.places.map { OtherParents.place(_1.group_class, learner: _1.learner, payer: _1.payer) }
    end

    def self.family(plan) = plan.learners.flat_map { StudentHolidays.told(_1) }

    # The parents who pay for something the plan cancels, when another parent set it.
    def self.other_payers(plan, by)
      (plan.items.map(&:payer) + plan.places.map(&:payer)).compact.uniq.reject { _1.id == by.id }
    end

    # What a plan changes with one coach, or of one payer's, for their notification: who is away,
    # the lessons cancelled, the weeks with no lesson made yet, and the class places given up (paid: not free).
    def self.changes(plan, coach: nil, payer: nil)
      items = plan.items.select { coach ? _1.coach == coach : _1.payer == payer }
      places = plan.places.select { coach ? _1.group_class.coach_profile == coach : _1.payer == payer }
      bookings = coach ? plan.bookings.select { _1.coach_profile == coach } : []
      { learner_names: (items.map(&:learner) + places.map(&:learner) + bookings.map(&:learner)).uniq.map(&:name),
        lessons: items.select(&:lesson).map do |item|
          { id: item.lesson.id, starts_at: item.starts_at.in_time_zone.iso8601, ends_at: item.ends_at.in_time_zone.iso8601,
            learner_name: item.learner.name, charged: item.decision.charged,
            free_code: (Lessons::Payment.new(item.lesson, now: Time.current).late_free_code if item.decision.charged) }.compact
        end,
        skipped_dates: items.reject(&:lesson).map { _1.starts_at.in_time_zone.to_date.iso8601 }.uniq,
        classes: places.map do |place|
          group_class = place.group_class
          { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
            learner_name: place.learner.name, paid: (true unless free?(place)) }.compact
        end }
    end

    # Nothing was, is or stays paid for a place given up: not late, in a month paid for, or with money going back to the card.
    def self.free?(place) = !place.monthly && place.late_charge_cents.nil? && Payments::PlaceMoneyBack.line([ place ], place.payer).nil?
    private_class_method :free?

    private

    def build_plan = Plan.new(@user, learners: @learners, starts_on: @starts_on, ends_on: @ends_on, now: @now, coach: @coach)

    # Set at the moment its changes are made: a class place it gives up is never earlier than the
    # holiday (Change knows the places a holiday gave up by that).
    def new_holiday(learner)
      StudentHoliday.create!(learner: learner, starts_on: @starts_on, ends_on: @ends_on, set_by: @user, coach_profile: @coach, created_at: @now)
    end

    # One notification for each coach, with what the holiday changes with them; and one for a
    # parent who pays, with what it changes of theirs. For a coach's holiday, everything it changes,
    # and whether the late charges were waived. The coach's own says to_coach (the push's words, Push::Words).
    def tell(user, coach: nil, payer: nil)
      data = { starts_on: @starts_on.iso8601, ends_on: @ends_on.iso8601, set_by_name: @user.name }
      data[:waived] = @waive if @coach
      data[:to_coach] = true if coach&.user_id == user.id
      Notify.record(user: user, kind: "student_holiday_set", data: data.merge(Set.changes(@plan, coach: coach, payer: payer)))
    end
  end
end
