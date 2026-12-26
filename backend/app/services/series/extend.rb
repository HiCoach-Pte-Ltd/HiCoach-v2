module Series
  # Series lessons are created 4 weeks ahead: every occurrence of an active series starting before
  # 00:00 Singapore time on today + 28 days exists as a lesson or a skipped week. A week with no
  # lesson is skipped when a coach holiday overlaps it at all (holiday), when a student holiday of the learner
  # covers it (student_holiday: the student's own, or one this coach set), or when a confirmed or
  # waiting-for-student lesson, or a group class with a student in it, takes its time (taken: a
  # one-off confirmed before the series existed; links_take_time: false leaves lesson links out);
  # otherwise its lesson is created. Weeks already started are left alone. Idempotent; never a second
  # lesson for a week. A lesson starting once a planned price rise has started takes the new rate,
  # and a rise that has started becomes the series' rate. A series with an end date (ends_on) has no
  # week after it; once the date has passed and none of its lessons is still to come, it is ended.
  class Extend
    AHEAD_DAYS = 28

    # HiCoach's fee on a week whose lesson isn't made yet, or never was: the one in force on the day its
    # lesson is made, the first day the week starts before 00:00 on that day + AHEAD_DAYS. A lesson that
    # exists has its own (HasFee).
    def self.fee_for(starts_at) = Fees.at((starts_at.in_time_zone.to_date - (AHEAD_DAYS - 1)).in_time_zone)

    # links_take_time: false while the coach accepts the series: a lesson link waiting for the
    # student then closes instead of skipping the week (Requests::AcceptSeries). The daily job keeps
    # the default.
    # tell_others: the child's other parents hear of a week with no lesson too (OtherParents): only the daily job,
    # where nothing else tells them.
    def initialize(series, now:, links_take_time: true, tell_others: false)
      @series = series
      @now = now
      @links_take_time = links_take_time
      @tell_others = tell_others
    end

    # The lessons created.
    def call
      CoachLock.with(@series.coach_profile) do
        @series.reload
        next [] unless @series.status == "active"

        @series.settle_rate!(@now)

        today = @now.in_time_zone.to_date
        occurrences = Occurrences.new(@series)
        weeks = weeks_ahead(occurrences)
        with_lessons = occurrences.lessons_for(weeks)
        made = weeks.filter_map do |occurrence|
          next if occurrence.status == "skipped" || with_lessons.key?(occurrence.usual_starts_at)

          create_or_skip(occurrence)
        end
        last_day = today + AHEAD_DAYS - 1
        @series.update!(lessons_created_until: last_day) if @series.lessons_created_until.nil? || @series.lessons_created_until < last_day
        @series.update!(status: "ended") if over?(today)
        made
      end
    end

    # The weeks `call` would make a lesson for if the series, waiting or not saved yet, were active: none of its
    # lessons is made, and no week is skipped.
    def weeks_to_make = weeks_ahead(Occurrences.new(@series)).reject { _1.status == "skipped" || skip_reason(_1) }

    # The day the daily job makes the lesson of the next week it hasn't come to yet, as things stand; nil with none on
    # or before `before`. Looks 4 weeks past those already made.
    def next_made_on(before:)
      from = ([ @series.lessons_created_until, @now.in_time_zone.to_date - 1 ].compact.max + 1).in_time_zone
      weeks = Occurrences.new(@series).between(from, from + AHEAD_DAYS.days).sort_by(&:starts_at)
      week = weeks.find { _1.status != "skipped" && _1.starts_at.to_date <= before && !skip_reason(_1) }
      week && [ week.starts_at.to_date - (AHEAD_DAYS - 1), @now.in_time_zone.to_date ].max
    end

    private

    def weeks_ahead(occurrences) = occurrences.between(@now, (@now.in_time_zone.to_date + AHEAD_DAYS).in_time_zone)

    # Past its end date, with no lesson still to come (a last week moved later keeps it running).
    def over?(today)
      @series.ends_on && @series.ends_on < today &&
        !@series.lessons.where(status: Lesson::OPEN_STATUSES).where("ends_at > ?", @now).exists?
    end

    # The lesson created, or nil when the week is skipped.
    def create_or_skip(occurrence)
      reason, holiday = skip_reason(occurrence)
      return create_lesson(occurrence) unless reason

      SkipWeek.call(@series, usual_starts_at: occurrence.usual_starts_at, reason: reason, holiday: holiday, now: @now)
      if @tell_others
        child = OtherParents::Child.new(learner: @series.learner, payer: @series.payer, coach: @series.coach_profile, times: [ occurrence.starts_at ])
        OtherParents.tell("cancelled", [ child ], series: @series)
      end
      nil
    end

    # Why the week can't have a lesson, with the coach's holiday when it is that; nil when it can.
    def skip_reason(occurrence)
      if (holiday = CoachHoliday.overlapping(@series.coach_profile_id, occurrence.starts_at, occurrence.ends_at)) then [ "holiday", holiday ]
      elsif student_holiday_on?(occurrence.starts_at.to_date) then [ "student_holiday" ]
      elsif taken?(occurrence) then [ "taken" ]
      end
    end

    # The learner's own holiday covers every coach; one a coach set covers only that coach.
    def student_holiday_on?(date)
      StudentHoliday.where(learner_id: @series.learner_id)
                    .where("coach_profile_id IS NULL OR coach_profile_id = ?", @series.coach_profile_id)
                    .where("starts_on <= :d AND ends_on >= :d", d: date).exists?
    end

    def taken?(occurrence)
      statuses = @links_take_time ? %w[confirmed waiting_for_student] : %w[confirmed]
      Lesson.where(coach_profile_id: @series.coach_profile_id, status: statuses)
            .where("starts_at < ? AND ends_at > ?", occurrence.ends_at, occurrence.starts_at)
            .any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, occurrence.starts_at, occurrence.ends_at) } ||
        Requests::TimeCheck.class_at?(@series.coach_profile, occurrence.starts_at, occurrence.ends_at)
    end

    def create_lesson(occurrence)
      lesson = Lesson.create!(
        coach_profile_id: @series.coach_profile_id, sport_id: @series.sport_id, learner_id: @series.learner_id,
        payer_id: @series.payer_id, recurring_series: @series, series_usual_starts_at: occurrence.usual_starts_at,
        starts_at: occurrence.starts_at, ends_at: occurrence.ends_at,
        location_name: @series.location_name, place_id: @series.place_id, location_detail: @series.location_detail,
        court_booker: @series.court_booker, title: @series.title,
        status: "confirmed", created_via: "series", rate_cents: @series.rate_for(occurrence.starts_at),
        cancellation_window_hours: @series.cancellation_window_hours, cancellation_night_before_minute: @series.cancellation_night_before_minute,
        weather_step_minutes: @series.weather_step_minutes,
        # A weekly lesson the coach booked as confirmed: its weeks made while the student can still
        # cancel free keep that time (Lesson#cancellation_window_closes_at).
        free_cancel_until: @series.free_cancel_until&.then { _1 if _1 > @now },
        # Each week is its own trip, at the distance charge the series was booked with.
        surcharge_cents: @series.surcharge_cents, surcharge_km: @series.surcharge_km,
        surcharge_tiers: @series.surcharge_tiers, surcharge_when_no_trip: @series.surcharge_when_no_trip,
        promo_code: @series.promo_code_for(occurrence.usual_starts_at), promo_most_cents: @series.promo_most_cents
      )
      if occurrence.status == "moved"
        SeriesWeek.find_by!(recurring_series: @series, usual_starts_at: occurrence.usual_starts_at).update!(lesson: lesson)
      end
      Requests::DeclineCompeting.close_classes(@series.coach_profile, starts_at: lesson.starts_at, ends_at: lesson.ends_at, now: @now)
      lesson
    end
  end
end
