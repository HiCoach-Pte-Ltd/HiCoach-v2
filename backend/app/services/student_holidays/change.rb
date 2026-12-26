module StudentHolidays
  # Removing a holiday the student set, or changing its dates (spec, "Student holidays and skipped
  # weeks": removing or shortening, Joshua, 9 Dec 2026). It follows the coach's own holiday
  # (Holidays::Change): changing the dates removes the days the new dates leave out and sets a
  # holiday on the days they add, so each follows its own rules.
  #
  # Days removed (the holiday's days from today on that the new dates leave out; all of them when
  # removing): a week of a weekly lesson the holiday skipped comes back at its usual time when it
  # starts more than 24 hours from now and the coach's time is still free (its cancelled lesson is
  # booked again; a week with no lesson yet is made by Series::Extend as usual). A week stays
  # skipped when it is less than 24 hours away, its cancellation was charged (a late cancellation),
  # the coach has given the time to someone else (the week is then skipped as taken) or is on
  # holiday then (skipped for the coach's holiday, so it comes back if the coach removes that), the
  # weekly lesson has ended, the learner is away for another holiday, or another time was picked
  # for the week (it waits for the coach or is booked). A member of a weekly class gets the weeks
  # back the same way: each week's class that is open, more than 24 hours away and not full. One-off
  # lessons, places in one-off classes and bookings taken back stay as they are: the student books
  # or joins again. Days already past are left as they were: a holiday that has started ends the
  # day before (today is free again); one that starts today or later is removed whole.
  #
  # Days added are set as Set sets a holiday. A holiday that has started keeps its first day.
  # Each coach something changes with is told once (student_holiday_removed or
  # student_holiday_changed), and so is a parent who pays when another parent made the change.
  #
  # A holiday a coach set for one student (spec "A coach's holiday for one student", Joshua, 9 Dec
  # 2026) is changed by the same rules, for what is with that coach only, by the coach, the student
  # or either parent of a child. When the student or a parent changes it, that coach is told even
  # when nothing comes back; when the coach changes it, everyone told when it was set is told
  # (Set.told_by_coach). waive: the coach waives what the days added cancel inside the window.
  #
  # Refuses (Requests::Refused): holiday_over (it has ended), invalid_date (new dates that are not
  # dates, end before they start or before today, start before today, or move the first day of a
  # holiday that has started), holiday_overlaps (another holiday of the learner's own shares a day), holiday_changed
  # (the dates were changed since, or have been changed to these already with the late charges waived, or not, the other way).
  class Change
    NOTICE = 24.hours

    # A week that comes back. lesson: its cancelled lesson, booked again; nil when none was made.
    Back = Struct.new(:week, :lesson, :series, :starts_at, :ends_at, keyword_init: true)
    # A lesson, or a week with no lesson made (lesson nil; week: its skipped week), that stays as
    # the holiday left it. why: one_off, soon, charged, taken, coach_away, away, ended, made_up
    # (another time was picked for the week: SkippedWeeks) or old_app (Lesson#old_app_money_back?).
    Staying = Struct.new(:week, :lesson, :learner, :coach, :starts_at, :ends_at, :why, keyword_init: true)
    # A week of a weekly class the learner is a member of. place: the place the holiday gave up, or
    # nil for a week made during the holiday, which gave the member none, or one given up before another
    # parent took over the weekly class (before_takeover?). why: nil when the place
    # comes back; soon or full when it stays given up.
    ClassWeek = Struct.new(:group_class, :place, :member, :why, keyword_init: true) do
      # Who pays for that week: the other parent, for one they added.
      def payer = place&.payer || member.payer
    end

    attr_reader :holiday, :back, :staying

    # dates: nil removes the holiday; [first day, last day] changes its dates (each a Date, or nil
    # for one that couldn't be read).
    # seen: [first day, last day] as the question showed them ("2026-12-19"): when somebody changed the dates since,
    # nothing is done (holiday_changed). Without it (an older app) nothing is compared.
    # shown: #shown as the review gave it, compared the same way.
    def initialize(holiday, by:, now:, dates: nil, waive: false, seen: nil, shown: nil)
      @holiday = holiday
      @learner = holiday.learner
      @coach = holiday.coach_profile
      @by = by
      @now = now
      @new_dates = dates
      @waive = by_coach? && waive
      @shown = shown
      @seen = Array(seen).map(&:to_s).compact_blank
    end

    # The coach of a coach's holiday is making the change.
    def by_coach? = @coach.present? && @coach.user_id == @by.id

    def removing? = @new_dates.nil?
    def started? = was[0] < today

    # The holiday's dates before the change.
    def was = @was ||= [ @holiday.starts_on, @holiday.ends_on ]

    # The holiday's dates once changed: nil when it is removed whole.
    def after
      if removing? then started? ? [ was[0], today - 1 ] : nil
      else @new_dates
      end
    end

    # The review: what would come back, stay and be cancelled. Changes nothing.
    def preview
      validate!
      sort_out
      self
    end

    # What it does, to compare and never to show (Shown): what comes back, what stays and why, and what the days added
    # cancel and cost. Read it after preview.
    def shown
      Digest::SHA256.hexdigest([ @back.map { [ _1.week.id, _1.starts_at.to_i ] },
                                 @staying.map { [ _1.lesson&.id || _1.week.id, _1.starts_at.to_i, _1.why ] },
                                 class_weeks.map { [ _1.group_class.id, _1.group_class.starts_at.to_i, _1.why ] },
                                 places_to_rejoin.map(&:id), added_plans.map(&:facts) ].to_json)
    end

    # Does it.
    def call
      ActiveRecord::Base.transaction do
        # A transaction-level lock: each is held until the change is made.
        StudentHolidays.coaches_of(@learner).each { |coach| CoachLock.with(coach) { coach } }
        @holiday.reload
        validate!
        refuse_other_dates
        refuse_other_waiver if by_coach? && after == was
        sort_out
        # The same dates again (a second press after a lost answer) do nothing.
        Shown.check!(@shown, shown, Copy.refusal("holiday_does_other")) unless after == was
        # Read before anything changes: what the days added cancel, and who is told.
        added_plans.each { _1.coaches && _1.resumes }
        told = coaches
        change_record!
        @back.each { bring_back(_1) }
        @staying.each { skip_for_the_coach(_1) }
        class_back.each { take_place_again(_1) }
        added_plans.each { Set.apply(_1, { @learner.id => @holiday }, by: @by, now: @now, waive: @waive) }
        @back.map(&:series).uniq.each { Series::Extend.new(_1, now: @now).call }
        # The same dates again (a second press after a lost answer) change nothing: everyone has been told.
        tell(told) unless after == was
        self
      end
    end

    # The plan for each run of days the new dates add.
    def added_plans
      @added_plans ||= added_ranges.map do |range|
        Plan.new(@by, learners: [ @learner ], starts_on: range.first, ends_on: range.last, now: @now, except: @holiday, coach: @coach)
      end
    end

    # The weeks of weekly classes whose place comes back, and those whose place stays given up.
    def class_back = class_weeks.reject(&:why)
    def class_staying = class_weeks.select(&:why)

    # The places the holiday gave up in classes the learner is not a weekly member of, in the days
    # removed: the student joins the class again.
    def places_to_rejoin
      @places_to_rejoin ||= given_up_places.reject { member_of(_1.group_class) }
    end

    # Every coach who is told: each the change does something with, and the coach of a coach's
    # holiday when someone else changes it. Never the one making the change.
    def coaches
      list = (@back.map { _1.series.coach_profile } + class_back.map { _1.group_class.coach_profile } + added_plans.flat_map(&:coaches)).uniq
      list |= [ @coach ] if @coach
      list.reject { _1.user_id == @by.id }
    end

    # Who hears of a change the coach of a coach's holiday makes, as when it was set (Set.told_by_coach).
    def told_by_coach
      (StudentHolidays.told(@learner) + @back.map { _1.series.payer } + class_back.map(&:payer) +
        added_plans.flat_map { Set.told_by_coach(_1) }).compact.uniq
    end

    private

    def today = @now.in_time_zone.to_date
    def old_days = was[0]..was[1]
    def new_days = removing? ? nil : @new_dates[0]..@new_dates[1]

    def validate!
      if was[1] < today
        # Removed already (a second press after a lost answer): gone, as one that hadn't started is.
        raise ActiveRecord::RecordNotFound if removing? && @holiday.removed?

        refuse("holiday_over")
      end
      return if removing?

      first, last = @new_dates
      dates_ok = [ first, last ].all?(Date) && last >= first && last >= today
      refuse("invalid_date", Copy.refusal("holiday_started")) if dates_ok && started? && first != was[0]
      refuse("invalid_date", Copy.refusal("holiday_date")) unless dates_ok && (started? || first >= today)
      refuse("invalid_date", Copy.refusal("holiday_too_long")) if Holidays.too_long?(first, last)
      others = Plan.covering(StudentHoliday.where(learner_id: @learner.id), @coach).where.not(id: @holiday.id)
                   .where("starts_on <= ? AND ends_on >= ?", last, first)
      return unless others.exists?

      own = @learner.user_id == @by.id
      refuse("holiday_overlaps", own ? Copy.refusal("holiday_overlaps") : Copy.child_holiday_overlaps(@learner.name))
    end

    # The same change again, its answer lost, is let through: it changes nothing.
    def refuse_other_dates
      return if @seen.empty? || @seen == was.map(&:iso8601) || after == was

      refuse("holiday_changed", "#{Copy.changed_since('somebody')} The dates now: #{Student::HolidaysPage.dates(*was)}.")
    end

    # The same dates again, with the switch for the late charges the other way: nothing is waived now, or taken back. updated_at
    # is when the dates were set or last changed.
    def refuse_other_waiver
      return if @holiday.late_charges_as_asked?(@waive, cancelled_at: @holiday.updated_at)

      refuse("holiday_changed", Copy.refusal(@waive ? "holiday_not_waived" : "holiday_waived"))
    end

    def refuse(code, message = Copy.refusal(code))
      raise ::Requests::Refused.new(code, message)
    end

    # The holiday's days from today on that the change frees, as runs of dates.
    def freed_ranges
      @freed_ranges ||= runs(([ was[0], today ].max..was[1]).reject { new_days&.cover?(_1) })
    end

    def added_ranges
      @added_ranges ||= removing? ? [] : runs(new_days.reject { old_days.cover?(_1) })
    end

    def runs(dates) = dates.slice_when { |a, b| b != a + 1 }.map { _1.first.._1.last }

    # Whole Singapore days, from 00:00 on the first to 00:00 after the last.
    def window(range) = [ range.first.in_time_zone, (range.last + 1).in_time_zone ]

    # A lesson, week or class that overlaps a freed day at all, and no day the holiday keeps.
    def freed?(starts_at, ends_at)
      freed_ranges.any? { Overlap.overlaps?(*window(_1), starts_at, ends_at) } &&
        !(new_days && Overlap.overlaps?(*window(new_days), starts_at, ends_at))
    end

    # The same of a week that would be on again at that time. The weekly lesson may have moved to another day since the
    # holiday skipped the week: the day it was on then (before) counts too.
    def week_freed?(before, starts_at, ends_at)
      freed?(starts_at, ends_at) ||
        (before.present? && freed?(*before) && !(new_days && Overlap.overlaps?(*window(new_days), starts_at, ends_at)))
    end

    def soon?(starts_at) = starts_at <= @now + NOTICE

    # Only what is with the coach a coach's holiday is for.
    def with_coach = @coach ? { coach_profile_id: @coach.id } : {}

    # Sorts what the holiday did in the freed days into what comes back and what stays.
    def sort_out
      @back = []
      @staying = []
      series_lessons = []
      # Those that come back at the time they had come first: it is theirs before another's that has moved to it.
      skipped_weeks.partition { _1.lesson && week_times(_1, _1.recurring_series).first == _1.lesson.starts_at }.flatten.each do |week|
        series = week.recurring_series
        lesson = week.lesson
        # A week whose lesson something else cancelled is not this holiday's to bring back.
        next if lesson && !(lesson.status == "cancelled" && lesson.cancellation&.student_holiday_id == @holiday.id)

        starts_at, ends_at = week_times(week, series)
        before = Series::Occurrences.new(series).time_before(week)
        unless starts_at && week_freed?(before, starts_at, ends_at)
          # Its old day is free again, and the weekly lesson's new one is still in the holiday.
          if lesson && freed?(*before)
            series_lessons << lesson.id
            @staying << Staying.new(week: week, lesson: lesson, learner: series.learner, coach: series.coach_profile,
                                    starts_at: lesson.starts_at, ends_at: lesson.ends_at, why: "new_day")
          end
          next
        end

        series_lessons << lesson.id if lesson
        why = SkippedWeeks.made_up?(series, week.usual_starts_at) ? "made_up" : why_not(series, lesson, starts_at, ends_at)
        if why
          @staying << Staying.new(week: week, lesson: lesson, learner: series.learner, coach: series.coach_profile,
                                  starts_at: starts_at, ends_at: ends_at, why: why)
        else
          @back << Back.new(week: week, lesson: lesson, series: series, starts_at: starts_at, ends_at: ends_at)
        end
      end
      Cancellation.where(student_holiday: @holiday).where.not(lesson_id: series_lessons)
                  .includes(lesson: [ :learner, { coach_profile: :user } ]).find_each do |cancellation|
        lesson = cancellation.lesson
        next unless lesson.status == "cancelled" && freed?(lesson.starts_at, lesson.ends_at)

        @staying << Staying.new(lesson: lesson, learner: lesson.learner, coach: lesson.coach_profile, starts_at: lesson.starts_at,
                                ends_at: lesson.ends_at, why: "one_off")
      end
      @back.sort_by!(&:starts_at)
      @staying.sort_by!(&:starts_at)
      class_weeks
      places_to_rejoin
    end

    # The weeks of the learner's weekly lessons that a student holiday skipped, around this holiday's
    # days; for a coach's holiday, of the weekly lessons with that coach.
    def skipped_weeks
      SeriesWeek.where(status: "skipped", reason: "student_holiday")
                .where(recurring_series_id: RecurringSeries.where(learner_id: @learner.id, **with_coach).select(:id))
                .where("usual_starts_at >= ? AND usual_starts_at < ?", was[0].in_time_zone - 8.days, (was[1] + 9).in_time_zone)
                .includes(lesson: :cancellation, recurring_series: [ :learner, :payer, :series_periods, :series_weeks, { coach_profile: :user } ])
                .to_a
    end

    # Why the week stays skipped, or nil when it comes back.
    def why_not(series, lesson, starts_at, ends_at)
      if series.status != "active" then "ended"
      elsif soon?(starts_at) then "soon"
      elsif lesson&.old_app_money_back? then "old_app"
      elsif lesson&.cancellation&.charged? then "charged"
      elsif away_otherwise?(series.coach_profile_id, starts_at) then "away"
      elsif CoachHoliday.overlapping(series.coach_profile_id, starts_at, ends_at) then "coach_away"
      elsif back_then?(series, starts_at, ends_at) || !free?(series, starts_at, ends_at) then "taken"
      end
    end

    # When a skipped week would be on again; nil when the weekly lesson has no such week any more.
    def week_times(week, series) = Series::Occurrences.new(series).time_back(week)

    # Another holiday covers the day: one this coach set for the learner (the learner's own can't
    # share a day with this one).
    def away_otherwise?(coach_profile_id, starts_at) = other_holiday(coach_profile_id, starts_at).present?
    def other_holiday(coach_profile_id, starts_at)
      StudentHoliday.where(learner_id: @learner.id).where.not(id: @holiday.id)
                    .where("coach_profile_id IS NULL OR coach_profile_id = ?", coach_profile_id)
                    .where("starts_on <= :d AND ends_on >= :d", d: starts_at.in_time_zone.to_date).order(:starts_on).first
    end

    # Whether another weekly lesson with the same coach comes back at that time in this same change.
    def back_then?(series, starts_at, ends_at)
      @back.any? { _1.series.coach_profile_id == series.coach_profile_id && Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
    end

    # Whether the coach can still take the weekly lesson at that time: no lesson booked or sent as a
    # link, no class, nobody else's weekly time and no holiday of the coach's (Requests::TimeCheck).
    def free?(series, starts_at, ends_at)
      coach = series.coach_profile
      link = Lesson.where(coach_profile_id: coach.id, status: "waiting_for_student").where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
      return false if link.exists?

      ::Requests::TimeCheck.refuse_unless_free!(coach, starts_at, ends_at, except_series: series)
      true
    rescue ::Requests::Refused
      false
    end

    # The learner's places that were given up since the holiday was set, in open classes in the
    # freed days that are still to start. A class they are in again isn't one of them, and one that both
    # parents gave up, one after the other, is there once: the place one of them pays for, else the first given up,
    # which is the one the holiday took: the other parent gave theirs up themselves.
    def given_up_places
      @given_up_places ||= GroupClassPlace.where(learner_id: @learner.id, status: "cancelled", cancelled_reason: nil).joins(:group_class)
                                          .where(group_classes: { status: "open", **with_coach }).where("group_classes.starts_at > ?", @now)
                                          .where("group_class_places.cancelled_at >= ?", @holiday.created_at)
                                          .includes(group_class: [ :group_class_series, :places, { coach_profile: :user } ])
                                          .where.not(group_class_id: GroupClassPlace.confirmed.where(learner_id: @learner.id).select(:group_class_id))
                                          .order(Arel.sql("group_class_places.late_charge_cents IS NULL, group_class_places.cancelled_at")).to_a.uniq(&:group_class_id)
                                          .select { freed?(_1.group_class.starts_at, _1.group_class.ends_at) }
                                          .sort_by { _1.group_class.starts_at }
    end

    def memberships
      @memberships ||= GroupClassMember.where(learner_id: @learner.id, status: "confirmed").index_by(&:group_class_series_id)
    end

    def member_of(group_class) = memberships[group_class.group_class_series_id]

    # Each week of a weekly class the learner is a member of, in the freed days, where they have no
    # place: the holiday gave it up, or the week was made during the holiday.
    def class_weeks
      @class_weeks ||= begin
        given_up = given_up_places.select { member_of(_1.group_class) }
                                  .map { ClassWeek.new(group_class: _1.group_class, place: (_1 unless before_takeover?(_1)), member: member_of(_1.group_class)) }
        never = GroupClass.where(group_class_series_id: memberships.keys, status: "open", **with_coach).where("starts_at > ?", @now)
                          .where.not(id: had_place.select(:group_class_id))
                          .includes(:group_class_series, :places, coach_profile: :user)
                          .select { freed?(_1.starts_at, _1.ends_at) }
                          .map { ClassWeek.new(group_class: _1, member: member_of(_1)) }
        (given_up + never).sort_by { _1.group_class.starts_at }.each { _1.why = _1.place&.late? ? "charged" : class_why_not(_1.group_class) }
      end
    end

    # A place another parent gave up free and then cancelled the entire series, before the one who pays for it now
    # booked it anew: that week is theirs, on their card.
    def before_takeover?(place)
      member = member_of(place.group_class)
      !place.late? && place.payer_id != member.payer_id && !member.cancelled_at.nil? && place.cancelled_at <= member.cancelled_at
    end

    # A place they have, or gave up. A parent's try that never went through (a declined card) isn't one.
    def had_place = GroupClassPlace.where(learner_id: @learner.id).merge(GroupClassPlace.confirmed.or(GroupClassPlace.where.not(cancelled_at: nil)))

    def class_why_not(group_class)
      if soon?(group_class.starts_at) then "soon"
      elsif away_otherwise?(group_class.coach_profile_id, group_class.starts_at) then "away"
      elsif group_class.places.count { _1.status == "confirmed" } >= group_class.capacity then "full"
      end
    end

    def change_record!
      if removing? && !started? then @holiday.destroy!
      elsif removing? then @holiday.update!(ends_on: today - 1)
      elsif after != was then @holiday.update!(starts_on: @new_dates[0], ends_on: @new_dates[1], updated_at: @now)
      end
    end

    # The cancelled lesson is booked again, at its own time or the weekly lesson's new one: the week goes back to the
    # weekly pattern, or, when the lesson had been moved on its own, stays moved to the lesson's time.
    def bring_back(item)
      week = item.week
      lesson = item.lesson
      unless lesson
        week.destroy!
        return
      end

      lesson.cancellation.destroy!
      lesson.move_to!(item.starts_at, item.ends_at, by: @by) unless lesson.starts_at == item.starts_at
      lesson.update!(status: "confirmed")
      ::Requests::DeclineCompeting.close_classes(lesson.coach_profile, starts_at: lesson.starts_at, ends_at: lesson.ends_at, now: @now)
      if lesson.starts_at == Series::Occurrences.new(item.series).pattern_start(week.usual_starts_at)
        week.destroy!
      else
        week.update!(status: "moved", reason: "coach_choice", starts_at: lesson.starts_at, ends_at: lesson.ends_at)
      end
    end

    # A week that stays skipped because of the coach is skipped for that now, not for the
    # student's holiday: taken, or the coach's own holiday. A lesson another holiday covers too is that holiday's now, and
    # comes back with it. Why it was cancelled stays as it was.
    def skip_for_the_coach(item)
      case item.why
      when "taken" then item.week.update!(reason: "taken")
      when "away" then item.lesson&.cancellation&.update!(student_holiday: other_holiday(item.coach.id, item.starts_at))
      when "coach_away"
        away = CoachHoliday.overlapping(item.coach.id, item.starts_at, item.ends_at)
        item.week.update!(reason: "holiday", coach_holiday: away)
        item.lesson&.cancellation&.update!(coach_holiday: away)
      end
    end

    def take_place_again(item)
      if item.place
        item.place.update!(status: "confirmed", cancelled_at: nil)
      else
        payer = item.member.payer
        item.group_class.place_for(@learner, payer).update!(payer: payer, status: "confirmed", cancelled_at: nil)
      end
      GroupClasses::TakePlaces.end_tries(item.group_class, @learner)
    end

    # One notification for each coach something changes with, and for a parent who pays when
    # another parent made the change.
    def tell(told)
      told.each { |coach| record(coach.user, coach: coach) }
      return tell_family if by_coach?

      payers = @back.map { _1.series.payer } + class_back.map(&:payer) + added_plans.flat_map { Set.other_payers(_1, @by) }
      payers = payers.compact.uniq.reject { _1.id == @by.id }
      payers.each { |payer| record(payer, payer: payer) }
      back = @back.map { OtherParents::Child.new(learner: @learner, payer: _1.series.payer, coach: _1.series.coach_profile, times: [ _1.starts_at ]) }
      back += class_back.map { OtherParents.place(_1.group_class, learner: @learner, payer: _1.payer) }
      OtherParents.tell("back", back, by: @by, told: payers)
      OtherParents.tell("cancelled", added_plans.flat_map { Set.children(_1) }, by: @by, told: payers)
    end

    # The coach changed a coach's holiday: the family hears all of it, and someone else who pays what is theirs.
    def tell_family
      family = StudentHolidays.told(@learner)
      told_by_coach.each { |user| family.include?(user) ? record(user, coach: @coach) : record(user, payer: user) }
    end

    # The coach's own notification says to_coach (the push's words, Push::Words).
    def record(user, coach: nil, payer: nil)
      back = @back.select { coach ? _1.series.coach_profile == coach : _1.series.payer == payer }
      classes = class_back.select { coach ? _1.group_class.coach_profile == coach : _1.payer == payer }
      added = added_plans.map { Set.changes(_1, coach: coach, payer: payer) }
      Notify.record(user: user, kind: removing? ? "student_holiday_removed" : "student_holiday_changed",
                    data: { was_starts_on: was[0].iso8601, was_ends_on: was[1].iso8601,
                            starts_on: after && after[0].iso8601, ends_on: after && after[1].iso8601,
                            changed_by_name: @by.name, learner_names: [ @learner.name ],
                            back_dates: back.map { _1.starts_at.in_time_zone.to_date.iso8601 }.uniq.sort,
                            back_classes: classes.map { class_data(_1.group_class) },
                            lessons: added.flat_map { _1[:lessons] }, skipped_dates: added.flat_map { _1[:skipped_dates] }.uniq.sort,
                            classes: added.flat_map { _1[:classes] } }.merge(@coach ? { waived: @waive } : {})
                                                                      .merge(coach&.user_id == user.id ? { to_coach: true } : { back_lessons: Lesson.back_on(back).map(&:id) }))
    end

    def class_data(group_class)
      { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
        learner_name: @learner.name }
    end
  end
end
