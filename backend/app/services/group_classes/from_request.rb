module GroupClasses
  # The coach accepts a booking, or a weekly request, that asks for a group class (spec, "A student
  # starts a class", Joshua, 8 and 11 Dec 2026): the class is made, the student who asked has the first
  # place in it, and its link is theirs to share. One student is enough for it to go ahead. Only people
  # with the link can find it.
  #
  # The request keeps its row, as "class_made", and its page leads to the class. A hold placed on the
  # card when the booking was asked for becomes the hold for the place: it is for the most a place can
  # cost already (Lessons::Payment). The weeks of a weekly class are held by ClassPaymentsJob.
  #
  # Run it inside the coach's lock, once the request is known to be waiting (Requests::AcceptBooking,
  # Requests::AcceptSeries).
  module FromRequest
    # made: the class, or the first week of a weekly one. skipped_on: the dates among the first weeks of
    # a weekly class whose time was taken.
    Result = Data.define(:made, :declined_names, :skipped_on)
    # What LessonLinks::Check asks about a weekly class's time.
    AskedTime = Struct.new(:coach, :starts_at, :duration_minutes, :repeats)

    def self.one_off(lesson, now:)
      # The class is the booking that asked for it, so it keeps that booking's fee.
      made = GroupClass.create!(starts_at: lesson.starts_at, ends_at: lesson.ends_at, fee: lesson.fee, **shared(lesson))
      lesson.update!(status: "class_made", group_class: made)
      declined = Requests::DeclineCompeting.call(lesson.coach_profile, starts_at: made.starts_at, ends_at: made.ends_at, except: made, now: now)
      TakePlaces.call([ lesson.learner ], payer: lesson.payer, classes: [ made ], now: now)
      place = made.places.find_by!(learner: lesson.learner)
      lesson.card_payments.open.each { _1.update!(lesson: nil, group_class_place: place) }
      Result.new(made: made, declined_names: declined, skipped_on: [])
    end

    # Refused (Requests::Refused) as the coach's own weekly class is (Create): its first week must be
    # free, and nothing else weekly can have its time.
    def self.weekly(request, now:)
      first = request.first_usual_date
      check = LessonLinks::Check.new(AskedTime.new(request.coach_profile, request.first_starts_at, request.duration_minutes, true), noun: "class")
      refusal = check.refusal
      raise Requests::Refused.new(refusal[:code], refusal[:message]) if refusal

      series = GroupClassSeries.create!(weekday: request.weekday, start_minute: request.start_minute, duration_minutes: request.duration_minutes,
                                        starts_on: first, ends_on: check.ends_on, **shared(request))
      request.update!(status: "class_made", group_class_series: series)
      weeks, declined = HoldWeeks.call(series, now: now)
      TakePlaces.call([ request.learner ], payer: request.payer, classes: weeks, now: now, every_week: true)
      planned = (first..series.weeks_created_until).select { series.runs_on?(_1) }
      Result.new(made: weeks.first, declined_names: declined, skipped_on: planned - weeks.map { _1.starts_at.in_time_zone.to_date })
    end

    def self.shared(request)
      { coach_profile: request.coach_profile, sport: request.sport, started_by: request.learner, title: request.title, location_name: request.location_name,
        place: request.place, location_detail: request.location_detail, capacity: request.capacity,
        min_students: request.min_students, rates: request.class_rates, surcharge_cents: request.surcharge_cents,
        surcharge_km: request.surcharge_km, surcharge_when_no_trip: request.surcharge_when_no_trip,
        cancellation_window_hours: request.cancellation_window_hours,
        cancellation_night_before_minute: request.cancellation_night_before_minute, weather_step_minutes: request.weather_step_minutes }
    end
    private_class_method :shared
  end
end
