module GroupClasses
  # The coach makes a group class to share as one link (spec, "Group classes", answers of 8 Dec
  # 2026). Refused for a time a confirmed lesson, a series or a holiday takes, as a lesson link is
  # (LessonLinks::Check). A one-off class doesn't hold its time: other students can still book it
  # until the first student joins the class.
  #
  # A weekly class (repeats; spec, "Weekly classes") holds its time every week from now on: its
  # first 4 weeks are made (ExtendWeekly; the first must be free, a later one that is taken is
  # skipped), and every request waiting for one of those times is declined and a lesson link there
  # closes (Requests::DeclineCompeting), as when a lesson is confirmed. When another of the coach's
  # weekly classes starts later at its time, it ends the week before that class's first one, or on
  # its own end date if that is sooner (LessonLinks::Check#ends_on). A weekly lesson request still
  # waiting that has room before this class isn't declined: it stops the week before the class when
  # the coach accepts it (Series::Clash.stop_for_class).
  class Create
    def initialize(coach_profile, params, now:)
      @coach = coach_profile
      @params = params
      @now = now
    end

    # The class made: for a weekly class, its first week's.
    def call
      CoachLock.with(@coach) do
        form = Form.new(@coach, @params, now: @now)
        check = LessonLinks::Check.new(form.time, until_date: form.ends_on, noun: "class")
        refusal = check.call[:refusal]
        raise Requests::Refused.new(refusal[:code], refusal[:message]) if refusal
        next weekly(form, [ form.ends_on, check.ends_on ].compact.min) if form.repeats

        GroupClass.create!(coach_profile: @coach, sport: form.sport, starts_at: form.starts_at, ends_at: form.ends_at, **shared(form))
      end
    end

    private

    def shared(form)
      { location_name: form.location_name, place: form.place, location_detail: form.location_detail, capacity: form.capacity, min_students: form.min_students, rates: form.rates.to_h,
        title: form.title, description: form.description, prerequisite: form.prerequisite, listed: form.listed,
        **@coach.booked_settings.slice(:cancellation_window_hours, :cancellation_night_before_minute, :weather_step_minutes) }
    end

    def weekly(form, ends_on)
      first = form.starts_at.in_time_zone
      series = GroupClassSeries.create!(coach_profile: @coach, sport: form.sport, weekday: first.to_date.cwday,
                                        start_minute: first.hour * 60 + first.min, duration_minutes: form.duration_minutes,
                                        starts_on: first.to_date, ends_on: ends_on, monthly_price_cents: form.monthly_price_cents,
                                        **shared(form))
      weeks = ExtendWeekly.new(series, now: @now).call
      keep = requests_with_room
      weeks.each { Requests::DeclineCompeting.call(@coach, starts_at: _1.starts_at, ends_at: _1.ends_at, except: keep, now: @now) }
      weeks.first
    end

    # The weekly lesson requests waiting for the coach that can run in the weeks before a weekly
    # class (this one included) and stop there.
    def requests_with_room
      Coach::Requests.waiting_series(@coach).includes(:series_periods, :series_weeks).select do |series|
        Series::Clash.stop_for_class(@coach, Series::Occurrences.new(series), from: @now)&.ends_on
      end
    end
  end
end
