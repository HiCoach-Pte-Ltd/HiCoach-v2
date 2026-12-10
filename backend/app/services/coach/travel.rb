module Coach
  # How far the coach travelled to their lessons and what an hour earns with that time counted (spec,
  # "Earnings dashboard": "Distance travelled" and "Real hourly earnings"), over the period chosen.
  #
  # A trip is to a lesson that went ahead, from the lesson or group class before it; from where the
  # coach's trips start when that ended more than an hour earlier or on another day. The trip home
  # isn't counted, nor are trips to group classes. Trips are driven, without live traffic.
  #
  # Google doesn't let a distance be kept (Trips), so each is asked for again when the figures are
  # opened: once for each pair of places, however many lessons share it.
  class Travel
    CREDIT = "Driving distances and times from Google Maps, without traffic.".freeze
    GAP = 1.hour
    TOP = 5
    # The most trips measured for one answer, the ones made most often first, so a long period can't
    # run up Google's bill.
    MOST_PAIRS = 40

    Measured = Data.define(:lesson, :metres, :seconds, :cents, :taught_seconds)

    def initialize(coach_profile, period: nil, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
      @period = InsightsPeriod.for(coach_profile, period, taught: TaughtTime.new(coach_profile, now: @now), now: @now)
    end

    # {period, hourly, distance, note, credit}; hourly and distance are nil when no trip can be measured.
    # Raises Trips::Unavailable when Google can't be asked.
    def call
      { period: @period.key, hourly: (hourly if measured.any?), distance: (distance if measured.any?), note: note, credit: CREDIT }
    end

    private

    # {with_travel: "S$58", teaching: "S$76", students: rows, places: rows}, the best hour first.
    def hourly
      { with_travel: an_hour(measured), teaching: an_hour(measured, travel: false),
        students: hour_rows(measured.group_by { _1.lesson.learner_id }) { _1.lesson.learner.name },
        places: hour_rows(measured.group_by { _1.lesson.place_id }) { _1.lesson.location_name || _1.lesson.place.address } }
    end

    # [{name, cents, line: "S$69 an hour", note: "5 h taught, 30 min travel"}]; the name is the newest lesson's.
    def hour_rows(groups)
      rows = groups.values.map do |list|
        { name: yield(list.max_by { _1.lesson.starts_at }), cents: hour_cents(list), line: "#{an_hour(list)} an hour",
          note: "#{Copy.duration(list.sum(&:taught_seconds) / 60)} taught, #{Copy.duration(minutes(list.sum(&:seconds)))} travel" }
      end
      rows.sort_by { [ -_1[:cents], _1[:name] ] }
    end

    def an_hour(list, travel: true) = Copy.money((hour_cents(list, travel: travel) / 100.0).round * 100)

    def hour_cents(list, travel: true)
      seconds = list.sum { _1.taught_seconds + (travel ? _1.seconds : 0) }
      seconds.zero? ? 0 : list.sum(&:cents) * 3600 / seconds
    end

    # {line: "115 km", to: "to 18 lessons this month", rows: [{name, metres, line: "34 km", note: "2
    # lessons, about 17 km each"}]}, the farthest first.
    def distance
      rows = measured.group_by { _1.lesson.learner_id }.values.map do |list|
        metres = list.sum(&:metres)
        { name: list.first.lesson.learner.name, metres: metres, line: km(metres),
          note: list.one? ? "1 lesson" : "#{list.size} lessons, about #{km(metres / list.size)} each" }
      end
      { line: km(measured.sum(&:metres)), to: "to #{lessons_words(measured.size)} #{@period.words}",
        rows: rows.sort_by { [ -_1[:metres], _1[:name] ] }.first(TOP) }
    end

    # Why some or all lessons aren't in the figures, or nil when they all are.
    def note
      return "This fills in after your first lesson in this time." if lessons.empty?

      left_out = lessons.size - measured.size
      return if left_out.zero?

      why = @coach.trips_start_place ? "a place was typed, not picked from the list, or is too far to measure" : "pick where your trips start in Settings"
      return @coach.trips_start_place ? "No trip can be measured: #{why}." : "To see this, #{why}." if measured.empty?

      "#{lessons_words(left_out)} left out: #{why}."
    end

    def measured
      @measured ||= begin
        trips = lessons.filter_map { |lesson| [ lesson, [ start_of(lesson), lesson.place ] ] if lesson.place && start_of(lesson) }
        pairs = trips.map(&:last).tally.sort_by { |_, times| -times }.first(MOST_PAIRS).map(&:first)
        routes = pairs.any? ? Trips.routes(pairs) : {}
        trips.filter_map { |lesson, pair| measure(lesson, routes[pair]) if routes[pair] }
      end
    end

    def measure(lesson, route)
      minutes = lesson.duration_minutes - lesson.weather_report&.unplayed_minutes.to_i
      Measured.new(lesson: lesson, metres: route.metres, seconds: route.seconds, taught_seconds: minutes * 60,
                   cents: worth.cents(lesson) * minutes / lesson.duration_minutes)
    end

    # Where the trip to a lesson began: a Place, or nil when that isn't known.
    def start_of(lesson)
      before = before_each[lesson]
      near = before && lesson.starts_at - before.ends_at <= GAP && before.ends_at.in_time_zone.to_date == lesson.starts_at.in_time_zone.to_date
      near ? before.place : @coach.trips_start_place
    end

    # { lesson or class => the one before it }, from the day before the period.
    def before_each
      @before_each ||= stops.each_cons(2).to_h { |before, after| [ after, before ] }
    end

    def stops
      @stops ||= begin
        times = (@period.range.begin - 1.day)...@period.range.end
        taught = Lesson.where(coach_profile: @coach, status: %w[confirmed completed], starts_at: times, ends_at: ..@now)
                       .includes(:learner, :place, :weather_report)
        classes = @coach.group_classes.with_students.where(starts_at: times, ends_at: ..@now).includes(:place)
        (taught.to_a + classes.to_a).sort_by(&:starts_at)
      end
    end

    def lessons = @lessons ||= stops.grep(Lesson).select { @period.range.cover?(_1.starts_at) }
    def worth = @worth ||= LessonWorth.new(lessons)
    def minutes(seconds) = (seconds / 60.0).round
    def lessons_words(count) = count == 1 ? "1 lesson" : "#{count} lessons"
    def km(metres) = metres < 1000 ? "#{(metres / 100.0).round / 10.0} km" : "#{(metres / 1000.0).round.to_fs(:delimited)} km"
  end
end
