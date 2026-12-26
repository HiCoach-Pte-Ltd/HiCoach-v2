module GroupClasses
  # A weekly class's weeks are made 4 weeks ahead, as a series' lessons are (Series::Extend): every
  # date it runs on, up to today + 27 days, has its GroupClass row or was skipped. The first week is
  # always made, however far ahead it is. A week whose time is not free when it is made (a confirmed
  # lesson, another class, a series' hold or a coach holiday) is skipped: it has no row and holds
  # nothing (spec, "Weekly classes", Recommended). Every member has a place in each week made,
  # except a member who is on holiday that day. A week that falls in a holiday the coach set before it was made
  # is made and cancelled at once, so its students are told as they are of a week made already (Close).
  # A class a student started has no week while they are away, after its first (StudentHolidays): they
  # cancel it for everyone (GiveUp).
  # Weeks already started are left alone. Idempotent; never a second class for a week.
  class ExtendWeekly
    AHEAD_DAYS = Series::Extend::AHEAD_DAYS

    def initialize(series, now:)
      @series = series
      @now = now
      @coach = series.coach_profile
    end

    # The classes made, soonest first.
    def call
      CoachLock.with(@coach) do
        @series.reload
        next [] unless @series.status == "active"

        @series.settle_terms!(@now)

        today = @now.in_time_zone.to_date
        last_day = [ today + AHEAD_DAYS - 1, @series.starts_on ].max
        first_day = [ today, @series.weeks_created_until&.next_day ].compact.max
        made = (first_day..last_day).select { @series.runs_on?(_1) }.filter_map { make_week(_1) }
        @series.update!(weeks_created_until: last_day) if @series.weeks_created_until.nil? || @series.weeks_created_until < last_day
        @series.update!(status: "ended") if @series.ends_on && @series.ends_on < today
        made
      end
    end

    private

    # The class made for that date, or nil when it has started, exists, its time is not free or the coach is away.
    def make_week(date)
      starts_at = @series.starts_at_on(date)
      ends_at = starts_at + @series.duration_minutes.minutes
      return if starts_at <= @now || @series.group_classes.exists?(starts_at: starts_at) || starter_away?(date)

      # Its first weeks are made with the class itself, before anyone comes every week.
      coach_away = @series.weeks_created_until && @series.coach_away_on(date)
      return unless coach_away || free?(starts_at, ends_at)

      coming = there_on(date)
      return if coach_away && coming.empty?

      week = GroupClass.create!(
        coach_profile: @coach, sport_id: @series.sport_id, group_class_series: @series, starts_at: starts_at, ends_at: ends_at,
        **@series.terms_on(date), capacity: @series.capacity, min_students: @series.min_students,
        title: @series.title, description: @series.description, prerequisite: @series.prerequisite,
        cancellation_window_hours: @series.cancellation_window_hours,
        cancellation_night_before_minute: @series.cancellation_night_before_minute,
        weather_step_minutes: @series.weather_step_minutes, started_by_id: @series.started_by_id,
        surcharge_cents: @series.surcharge_cents, surcharge_km: @series.surcharge_km, surcharge_when_no_trip: @series.surcharge_when_no_trip
      )
      coming.each { week.places.create!(learner_id: _1.learner_id, payer_id: _1.payer_id, status: "confirmed") }
      unless coach_away
        Requests::DeclineCompeting.close_classes(@coach, starts_at: starts_at, ends_at: ends_at, now: @now)
        return week
      end

      Close.call([ week ], reason: "holiday", now: @now)
      nil
    end

    # A member who is away that day (StudentHolidays) has no place in that week, and keeps the later ones.
    def there_on(date)
      away = StudentHolidays.away_ids(members.map(&:learner_id), @coach, date)
      members.select { _1.there_on?(date) && !away.include?(_1.learner_id) }
    end

    def starter_away?(date)
      @series.started_by_id && date > @series.starts_on && StudentHolidays.away_ids([ @series.started_by_id ], @coach, date).any?
    end

    def free?(starts_at, ends_at)
      Requests::TimeCheck.refuse_unless_free!(@coach, starts_at, ends_at, except_weekly: @series)
      true
    rescue Requests::Refused
      false
    end

    def members
      @members ||= @series.members.confirmed.order(:created_at, :id).to_a
    end
  end
end
