module Holidays
  # The coach sets a holiday for whole Singapore days (spec, "Coach holidays" and "Series cancellations
  # and holidays"), after the review (Coach::HolidayPreview, which says what each rule does and refuses
  # as this does: invalid_date, holiday_overlaps; a second call for the same days gets holiday_overlaps
  # and changes nothing).
  #
  # Inside the coach's lock: the holiday is recorded with set_at = now, the 24-hour rule's clock; each
  # week of an active series in the dates is skipped (Series::SkipWeek, reason holiday: its lesson, when
  # made, is cancelled as coach_holiday, with its point, and a week not made yet is never made); every
  # other confirmed or waiting-for-student lesson in the dates that has not started is cancelled
  # coach_holiday (a point when it is less than 24 hours away: one per lesson, never two); waiting
  # bookings and students' requests to move a lesson into the dates are declined (no point), the coach's own
  # proposals into them lapse; and each payer affected is told once (Notify
  # coach_holiday). A waiting series request is left: its weeks in the holiday are skipped when it is
  # accepted (Series::Extend). Every group class in the dates that hasn't started is cancelled, and
  # its students are told (GroupClasses::Close, reason holiday; nobody is charged). A class follows
  # the lesson rules: one with a student in it that is less than 24 hours away gets a point too.
  class Set
    # points: false when staff close a day for a coach who can't (Admin::CoachDays): no penalty point.
    # shown: the review's, as it was sent back; nil from an older app, and then nothing is compared.
    def initialize(coach_profile, starts_on:, ends_on:, now:, points: true, shown: nil)
      @coach = coach_profile
      @starts_on = starts_on
      @ends_on = ends_on
      @now = now
      @points = points
      @shown = shown
    end

    # The review as it was before setting, with done: the Holiday-done card.
    def call
      CoachLock.with(@coach) do
        preview = Coach::HolidayPreview.new(@coach, starts_on: @starts_on, ends_on: @ends_on, now: @now)
        review = preview.call
        Shown.check!(@shown, preview.shown, Copy.refusal("holiday_does_other"))
        holiday = CoachHoliday.create!(coach_profile: @coach, starts_on: @starts_on, ends_on: @ends_on, set_at: @now)

        children = Set.children(preview.items, @coach)
        payers = preview.student_rows.map(&:payer).uniq
        classes = Set.apply(preview, holiday, now: @now, payers: payers, points: @points)
        payers.each { tell(_1, preview.student_rows, holiday, classes[_1.id]) }
        OtherParents.tell("cancelled", children)
        review.merge(done: preview.done)
      end
    end

    # Does what a preview (Coach::HolidayPreview, after call) plans, for the holiday: declines the
    # requests, lapses the coach's proposals, and skips or cancels each lesson and week. Tells no one
    # about the holiday itself: the caller does, once per payer. Holidays::Change uses it for the days a
    # change of dates adds. Run it inside the coach's lock, with holiday.set_at the 24-hour rule's clock.
    # payers: those the caller tells. Returns what it tells them of their group classes too, by their id, so one
    # holiday is one notice; anyone else in a class is told of the class (GroupClasses::Close).
    def self.apply(preview, holiday, now:, payers:, points: true)
      coach_user = holiday.coach_profile.user
      preview.declined_requests.each do |request|
        if request.is_a?(RescheduleRequest) then ::Reschedules::Answer.decline!(request, by: coach_user, now: now)
        else ::Requests::DeclineBooking.close(request)
        end
      end
      preview.lapsed_proposals.each { _1.update!(status: "lapsed", updated_at: now) }
      preview.items.each { skip_or_cancel(_1, holiday, now, points) }
      preview.unclaimed_links.each { LessonLinks::Withdraw.call(_1, now: now) }
      late = points ? preview.late_classes : []
      told = {}
      GroupClasses::Close.call(preview.classes, reason: "holiday", now: now) { |payer, data| told[payer.id] = data if payers.include?(payer) }
      late.each do
        PenaltyPoint.create!(coach_profile: holiday.coach_profile, group_class: _1, reason: "holiday_within_24_hours", given_at: now)
      end
      told
    end

    # The booked lessons and weeks a holiday cancels, for the children's other parents. Read before they are cancelled:
    # a lesson link nobody accepted was never booked.
    def self.children(items, coach)
      items.reject { _1.lesson&.status == "waiting_for_student" }.select(&:payer).map { OtherParents::Child.new(learner: _1.learner, payer: _1.payer, coach: coach, times: [ _1.starts_at ]) }
    end

    # The day of each lesson, soonest first, for a notice.
    def self.days(times) = times.sort.map { _1.in_time_zone.to_date.iso8601 }

    # A series week goes through SkipWeek, which cancels its lesson and gives its point; a lesson with
    # no series cancels the same way, so the rules are one.
    def self.skip_or_cancel(item, holiday, now, points)
      if item.series
        Series::SkipWeek.call(item.series, usual_starts_at: item.usual_starts_at, reason: "holiday", holiday: holiday, tell: false, points: points, now: now)
      else
        Series::SkipWeek.cancel(item.lesson, holiday: holiday, points: points, now: now)
      end
    end
    private_class_method :skip_or_cancel

    private

    # One notification per payer, whatever they lost: the dates, when lessons resume (the earliest of
    # their learners') and the dates skipped, the same for each learner, and their group classes.
    def tell(payer, rows, holiday, classes)
      mine = rows.select { _1.payer == payer }
      # Weeks of a weekly lesson too far ahead to have a lesson yet: they can come back before the email leaves too.
      weeks = mine.flat_map(&:items).reject(&:lesson).map { { series_id: _1.series.id, usual_starts_at: _1.usual_starts_at.iso8601, starts_at: _1.starts_at.iso8601, learner_name: _1.learner.name } }
      Notify.record(user: payer, kind: "coach_holiday", holiday: holiday,
                    data: { coach_name: @coach.user.name, starts_on: @starts_on.iso8601, ends_on: @ends_on.iso8601,
                            resume_on: mine.filter_map(&:date).min&.iso8601,
                            skipped_dates: mine.flat_map(&:items).map { _1.starts_at.in_time_zone.to_date.iso8601 }.uniq.sort,
                            cancelled_lessons: mine.flat_map(&:items).filter_map(&:lesson).map(&:id),
                            **({ cancelled_weeks: weeks } if weeks.any?),
                            learners: mine.map { { name: _1.learner.name, cancelled: Set.days(_1.items.map(&:starts_at)), resume_on: _1.date&.iso8601 } },
                            **({ classes: [ classes ] } if classes) })
    end
  end
end
