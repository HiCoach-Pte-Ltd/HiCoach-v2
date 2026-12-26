module Holidays
  # Removing one of the coach's holidays, or changing its dates (spec, "Decisions from the plan review",
  # 7 Dec 2026). Changing the dates removes the days the new dates leave out and sets a holiday on the
  # days they add, so each follows its own rules; the coach reviews both on one screen and each payer is
  # told once, about what changed for them.
  #
  # Days removed (the holiday's days from today on that the new dates leave out; all of them when
  # removing): a series week the holiday skipped comes back when it starts more than 24 hours from now
  # (its cancelled lesson is booked again; a week with no lesson yet is made by Series::Extend as
  # usual), unless the learner is on their own holiday then. A week less than 24 hours away and every
  # one-off lesson the holiday cancelled stay cancelled, and so does one whose money from the old app goes back
  # (Lesson#old_app_money_back?). Points the holiday gave stay, and requests it
  # declined stay declined. Every group class it cancelled stays cancelled too. Days already past are
  # left as they were: a holiday that has started ends the day before (today is free again); one that starts today or later is removed whole.
  #
  # Days added (the new dates the holiday did not have) are set as Holidays::Set sets a holiday, the
  # 24-hour rule counting from now. A holiday that has started keeps its first day.
  #
  # Refuses (Requests::Refused): holiday_over (it has ended), invalid_date (new dates that are not dates,
  # end before they start or before today, start before today, or move the first day of a holiday that
  # has started), holiday_overlaps (another of the coach's holidays shares a day).
  class Change
    NOTICE = 24.hours

    # A series week that comes back. lesson: its cancelled lesson, booked again; nil when none was made.
    Back = Struct.new(:week, :lesson, :series, :starts_at, :ends_at, keyword_init: true)

    # seen: [first day, last day] as the review showed them ("2026-12-24"): changed on another phone since, nothing is
    # done (holiday_changed). shown: the review's, compared the same way (shown_changed). Without them (an older app)
    # nothing is compared.
    def initialize(holiday, now:, starts_on: nil, ends_on: nil, seen: nil, shown: nil)
      @holiday = holiday
      @coach = holiday.coach_profile
      @now = now
      @new_dates = starts_on.nil? && ends_on.nil? ? nil : [ starts_on, ends_on ]
      @seen = Array(seen).map(&:to_s).compact_blank
      @shown = shown
    end

    # The review, changing nothing.
    def preview
      validate!
      review
    end

    # Does it: the review as it was before, with done.
    def call
      CoachLock.with(@coach) do
        @holiday.reload
        validate!
        refuse_other_dates
        result = review
        # The same dates again (a second press after a lost answer) do nothing.
        Shown.check!(@shown, result[:shown], Copy.refusal("holiday_does_other")) unless after == [ @holiday.starts_on, @holiday.ends_on ]
        apply!
        result.merge(done: done)
      end
    end

    private

    def removing? = @new_dates.nil?
    def today = @now.in_time_zone.to_date
    def started? = @holiday.starts_on < today
    def old_days = @holiday.starts_on..@holiday.ends_on
    def new_days = removing? ? nil : @new_dates[0]..@new_dates[1]

    # The holiday's dates once changed: nil when it is removed whole.
    def after
      if removing? then started? ? [ @holiday.starts_on, today - 1 ] : nil
      else @new_dates
      end
    end

    def validate!
      if @holiday.ends_on < today
        # Removed already (a second press after a lost answer): gone, as one that hadn't started is.
        raise ActiveRecord::RecordNotFound if removing? && @holiday.removed?

        refuse("holiday_over")
      end
      return if removing?

      first, last = @new_dates
      dates_ok = [ first, last ].all?(Date) && last >= first && last >= today
      refuse("invalid_date", "holiday_started") if dates_ok && started? && first != @holiday.starts_on
      refuse("invalid_date", "holiday_date") unless dates_ok && (started? || first >= today)
      refuse("invalid_date", "holiday_too_long") if Holidays.too_long?(first, last)
      others = CoachHoliday.where(coach_profile: @coach).where.not(id: @holiday.id).where("starts_on <= ? AND ends_on >= ?", last, first)
      refuse("holiday_overlaps") if others.exists?
    end

    # The same change again, its answer lost, is let through: it changes nothing.
    def refuse_other_dates
      was = [ @holiday.starts_on, @holiday.ends_on ]
      return if @seen.empty? || @seen == was.map(&:iso8601) || after == was

      raise ::Requests::Refused.new("holiday_changed", "#{Copy.changed_since('you', 'on another phone or computer')} " \
                                                       "The dates now: #{Coach::HolidayLines.range(*was)}.")
    end

    def refuse(code, copy = code)
      raise ::Requests::Refused.new(code, Copy.refusal(copy))
    end

    # The holiday's days from today on that the change frees, as runs of dates.
    def freed_ranges
      @freed_ranges ||= runs(([ @holiday.starts_on, today ].max..@holiday.ends_on).reject { new_days&.cover?(_1) })
    end

    def added_ranges
      @added_ranges ||= removing? ? [] : runs(new_days.reject { old_days.cover?(_1) })
    end

    def runs(dates) = dates.slice_when { |a, b| b != a + 1 }.map { _1.first.._1.last }

    # Whole Singapore days, from 00:00 on the first to 00:00 after the last.
    def window(range) = [ range.first.in_time_zone, (range.last + 1).in_time_zone ]

    # A lesson or week that overlaps a freed day at all, and no day the holiday keeps.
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

    def added_previews
      @added_previews ||= added_ranges.map do |range|
        Coach::HolidayPreview.new(@coach, starts_on: range.first, ends_on: range.last, now: @now, except: @holiday)
      end
    end

    # Sorts what the holiday did in the freed days into what comes back and what stays cancelled.
    def sort_out
      return if @back

      @back = []
      @staying = []
      @away = []
      @other_holiday = []
      series_lessons = []
      weeks = SeriesWeek.where(coach_holiday: @holiday, status: "skipped")
                        .includes(lesson: :cancellation, recurring_series: %i[learner payer series_periods series_weeks]).order(:usual_starts_at, :id).to_a
      # Those that had their time until this holiday come first: it is theirs before another's that would come to it.
      weeks.partition { had_time?(_1) }.flatten.each do |week|
        series = week.recurring_series
        starts_at, ends_at = week_times(week, series)
        lesson = lesson_of(week)
        before = Series::Occurrences.new(series).time_before(week) if lesson || week.lesson.nil?
        next unless starts_at && week_freed?(before, starts_at, ends_at)

        series_lessons << lesson.id if lesson
        # A week another time was picked for (SkippedWeeks) stays as it is.
        if series.status != "active" || starts_at <= @now + NOTICE || lesson&.old_app_money_back? || SkippedWeeks.made_up?(series, week.usual_starts_at) ||
           @back.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) } ||
           (before && (before.first != starts_at || (lesson && !had_time?(week))) && taken?(series, starts_at, ends_at))
          @staying << lesson if lesson
        elsif (other = other_holiday(starts_at, ends_at))
          @other_holiday << [ week, lesson, other ]
          @staying << lesson if lesson
        elsif (away = student_away(series, starts_at))
          @away << [ week, lesson, away ]
          @staying << lesson if lesson
        else
          @back << Back.new(week: week, lesson: lesson, series: series, starts_at: starts_at, ends_at: ends_at)
        end
      end
      Cancellation.where(coach_holiday: @holiday).where.not(lesson_id: series_lessons).includes(lesson: %i[learner payer]).find_each do |cancellation|
        lesson = cancellation.lesson
        @staying << lesson if lesson.status == "cancelled" && freed?(lesson.starts_at, lesson.ends_at)
      end
      @back.sort_by!(&:starts_at)
      @staying.sort_by!(&:starts_at)
    end

    # The week's lesson, when this holiday keeps it cancelled.
    def lesson_of(week)
      week.lesson if week.lesson&.status == "cancelled" && week.lesson.cancellation&.coach_holiday_id == @holiday.id
    end

    # Whether its lesson would come back at the time it had when a holiday of the coach's cancelled it. One that a student's
    # holiday cancelled first, and handed to this one, may have lost its time to somebody else in between.
    def had_time?(week)
      lesson = lesson_of(week)
      lesson.present? && lesson.cancellation.reason == "coach_holiday" && week_times(week, week.recurring_series).first == lesson.starts_at
    end

    # When a skipped week would be on again.
    def week_times(week, series) = Series::Occurrences.new(series).time_back(week)

    # Another holiday of the coach's at that time: the weekly lesson has moved into it since.
    def other_holiday(starts_at, ends_at)
      CoachHoliday.where.not(id: @holiday.id).overlapping(@coach.id, starts_at, ends_at)
    end

    # Whether something else has the weekly lesson's new time that week, a lesson link waiting for its student too. No
    # holiday counts here.
    def taken?(series, starts_at, ends_at)
      return true if Lesson.where(coach_profile: @coach, status: "waiting_for_student").exists?([ "starts_at < ? AND ends_at > ?", ends_at, starts_at ])

      ::Requests::TimeCheck.refuse_unless_free!(@coach, starts_at, ends_at, except_series: series)
      false
    rescue ::Requests::Refused => e
      e.code != "on_holiday"
    end

    # The learner's own holiday covers every coach; one a coach set covers only that coach (as
    # Series::Extend).
    def student_away(series, starts_at)
      StudentHoliday.where(learner_id: series.learner_id)
                    .where("coach_profile_id IS NULL OR coach_profile_id = ?", @coach.id)
                    .where("starts_on <= :d AND ends_on >= :d", d: starts_at.in_time_zone.to_date).order(:starts_on).first
    end

    def review
      @review ||= begin
        sort_out
        added = added_previews.map(&:call)
        declined = added_previews.flat_map(&:declined_requests)
        { holiday: { id: @holiday.id, starts_on: @holiday.starts_on.iso8601, ends_on: @holiday.ends_on.iso8601 },
          after: after && { starts_on: after[0].iso8601, ends_on: after[1].iso8601 },
          warning: removing? ? nil : Coach::HolidayLines.long_warning(*@new_dates),
          back: @back.map { back_card(_1) },
          back_line: Coach::HolidayLines.back(@back.map { [ _1.series.learner.name, _1.starts_at ] }),
          staying: @staying.map { staying_card(_1) },
          staying_line: Coach::HolidayLines.staying(@staying.map { [ _1.learner.name, _1.starts_at ] }),
          cancelled: added.flat_map { _1[:lessons] },
          classes: added.flat_map { _1[:classes] },
          requests: { count: declined.size, line: added.filter_map { _1.dig(:requests, :line) }.join(" ").presence },
          students: told_rows.map { { name: _1[:name], line: Coach::HolidayLines.changed(back: _1[:back], cancelled: _1[:cancelled]) } },
          what_happens: what_happens,
          shown: shown,
          done: nil }
      end
    end

    # What it does, to compare and never to show (Shown): what comes back, what stays cancelled, and what the days added
    # cancel, with the penalty points.
    def shown
      Digest::SHA256.hexdigest([ @back.map { [ _1.week.id, _1.starts_at.to_i ] }, @staying.map { [ _1.id, _1.starts_at.to_i ] },
                                 staying_classes.map { |title, starts_at| [ title, starts_at.to_i ] }, added_previews.map(&:facts) ].to_json)
    end

    # The group classes to come that a holiday cancelled in the freed days: none comes back. One made again and cancelled by
    # a second holiday counts once.
    def staying_classes
      @staying_classes ||= GroupClass.where(coach_profile: @coach, status: "cancelled", cancelled_reason: "holiday").where("starts_at > ?", @now)
                                     .order(:starts_at).select { freed?(_1.starts_at, _1.ends_at) }.map { [ _1.shown_title, _1.starts_at ] }.uniq
    end

    # A lesson that stays cancelled, with who and what it was, so the app can open a lesson link for the
    # same student and sport. payer_id is nil for a link nobody has claimed yet; the app then offers no button.
    def staying_card(lesson)
      Coach::LessonCard.call(lesson).merge(learner_id: lesson.learner_id, payer_id: lesson.payer_id, sport_id: lesson.sport_id)
    end

    # A week that comes back, as the lesson it will be.
    def back_card(item)
      series = item.series
      place = item.lesson || series
      Coach::LessonCard.card(id: item.lesson&.id, starts_at: item.starts_at, ends_at: item.ends_at, learner: series.learner, payer: series.payer,
                             location_name: place.location_name, location_detail: place.location_detail,
                             private_note: item.lesson&.coach_private_note.presence, status: "confirmed", late_cancellation: false,
                             series: { weekday: Series::Occurrences.new(series).pattern_start(item.week.usual_starts_at).to_date.cwday }, reschedule: nil)
    end

    # One row per payer and learner who is told: the dates back on and the dates newly cancelled.
    def told_rows
      @told_rows ||= begin
        rows = Hash.new { |hash, key| hash[key] = { back: [], cancelled: [] } }
        @back.each { rows[[ _1.series.payer, _1.series.learner ]][:back] << _1.starts_at }
        added_previews.each { |preview| preview.items.each { rows[[ _1.payer, _1.learner ]][:cancelled] << _1.starts_at } }
        rows.map do |(payer, learner), dates|
          own = learner.user_id == payer.id
          { payer: payer, learner: learner, name: own ? payer.name : "#{payer.name}, for #{learner.name}", back: dates[:back], cancelled: dates[:cancelled] }
        end
      end
    end

    def what_happens
      lines = freed_ranges.map { Coach::HolidayLines.open_again(_1.first, _1.last) }
      lines << Coach::HolidayLines::PAST_DAYS_STAY if removing? && started?
      lines += added_ranges.map { Coach::HolidayLines.blocked(_1.first, _1.last) }
      lines << Coach::HolidayLines::NOTICE_STAYS if @staying.any? { _1.starts_at > @now && _1.starts_at <= @now + NOTICE }
      lines << Coach::HolidayLines::OLD_APP_STAYS if @staying.any? { _1.starts_at > @now && _1.old_app_money_back? }
      lines << Coach::HolidayLines.classes_staying(staying_classes) if staying_classes.any?
      lines << Coach::HolidayLines::POINTS_STAY if @staying.any? || @back.any? || staying_classes.any?
      lines
    end

    def apply!
      change_record!
      @back.each { bring_back(_1) }
      # They are that holiday's now, and come back with it. Why the lesson was cancelled stays as it was.
      @away.each do |week, lesson, away|
        week.update!(reason: "student_holiday", coach_holiday: nil)
        lesson&.cancellation&.update!(student_holiday: away)
      end
      @other_holiday.each { |week, lesson, other| [ week, lesson&.cancellation ].compact.each { _1.update!(coach_holiday: other) } }
      payers = told_rows.map { _1[:payer] }.uniq
      added = Set.children(added_previews.flat_map(&:items), @holiday.coach_profile)
      classes = added_previews.map { Holidays::Set.apply(_1, @holiday, now: @now, payers: payers) }
      @back.map(&:series).uniq.each { Series::Extend.new(_1, now: @now).call }
      tell(classes)
      tell_other_parents(added)
    end

    def change_record!
      if removing? && !started? then @holiday.destroy!
      elsif removing? then @holiday.update!(ends_on: today - 1)
      else
        @holiday.update!({ starts_on: @new_dates[0], ends_on: @new_dates[1] }.merge(added_ranges.any? ? { set_at: @now } : {}))
      end
    end

    # The cancelled lesson is booked again, at its own time or the weekly lesson's new one: the week goes back to the
    # series' pattern, or, when the lesson had been moved on its own, stays moved to the lesson's time.
    def bring_back(item)
      week = item.week
      lesson = item.lesson
      unless lesson
        week.destroy!
        return
      end

      lesson.cancellation.destroy!
      lesson.move_to!(item.starts_at, item.ends_at) unless lesson.starts_at == item.starts_at
      lesson.update!(status: "confirmed")
      ::Requests::DeclineCompeting.close_classes(lesson.coach_profile, starts_at: lesson.starts_at, ends_at: lesson.ends_at, now: @now)
      if lesson.starts_at == Series::Occurrences.new(item.series).pattern_start(week.usual_starts_at)
        week.destroy!
      else
        week.update!(status: "moved", reason: "coach_choice", starts_at: lesson.starts_at, ends_at: lesson.ends_at, coach_holiday: nil)
      end
    end

    # One notification per payer: the dates back on and the dates newly cancelled, whose they are, and the group
    # classes newly cancelled (classes: Holidays::Set.apply's, for each stretch of days added).
    def tell(classes)
      told_rows.group_by { _1[:payer] }.each do |payer, rows|
        theirs = classes.filter_map { _1[payer.id] }
        Notify.record(user: payer, kind: removing? ? "coach_holiday_removed" : "coach_holiday_changed",
                      holiday: (@holiday unless @holiday.destroyed?),
                      data: { coach_name: @holiday.coach_profile.user.name,
                              starts_on: @holiday.starts_on.iso8601, ends_on: (after && after[1].iso8601),
                              back_dates: rows.flat_map { _1[:back] }.map { _1.in_time_zone.to_date.iso8601 }.uniq.sort,
                              cancelled_dates: rows.flat_map { _1[:cancelled] }.map { _1.in_time_zone.to_date.iso8601 }.uniq.sort,
                              back_lessons: Lesson.back_on(@back.select { _1.series.payer == payer }).map(&:id),
                              learners: rows.map { { name: _1[:learner].name, back: Holidays::Set.days(_1[:back]), cancelled: Holidays::Set.days(_1[:cancelled]) } },
                              **({ classes: theirs } if theirs.any?) })
      end
    end

    def tell_other_parents(added)
      back = @back.map { OtherParents::Child.new(learner: _1.series.learner, payer: _1.series.payer, coach: @holiday.coach_profile, times: [ _1.starts_at ]) }
      OtherParents.tell("back", back)
      OtherParents.tell("cancelled", added)
    end

    def done
      { title: removing? ? "Holiday removed" : "Holiday dates changed",
        lines: [ @review[:back_line], @review[:staying_line], Coach::HolidayLines.classes_staying(staying_classes), *cancelled_done[:lines] ].compact,
        told: (names = told_rows.map { _1[:payer].name }.uniq).empty? ? nil : "#{names.to_sentence} #{names.size == 1 ? 'has' : 'have'} been told",
        long: { told: Coach::HolidayLines.long_told(names) }.compact.presence }
    end

    def cancelled_done
      return { lines: [] } if added_previews.empty?

      cancelled = added_previews.flat_map { |preview| preview.items.select(&:lesson) }
      payers = Copy.line_names(cancelled.map { _1.payer.name })
      classes = added_previews.flat_map(&:classes)
      joined = GroupClasses::Card.joined_counts(classes)
      Coach::HolidayLines.done(lessons: cancelled.map { [ _1.learner.name, payers[_1.payer.name], _1.starts_at, _1.payment ] }, told: [], resumes: [],
                               classes: classes.map { [ _1.shown_title, _1.starts_at, joined[_1.id] ] })
    end
  end
end
