module GroupClasses
  # Weather stops a class partway (spec, "Paying for a class", Joshua, 11 Dec 2026): the coach says
  # when, and each student pays only for the time played, rounded up to the weather step the class
  # was made with (Weather.played_minutes). No credit is given, unlike for a lesson. The class keeps
  # its time, and is charged for when it would have ended (Settle). Each payer is told
  # (class_weather_stopped).
  #
  # It can be reported once, while the class is on and somebody is in it. Refused
  # (Requests::Refused): not_reportable, and invalid_time for a time that isn't one offered.
  class WeatherStop
    def self.open?(group_class, joined:, now:)
      group_class.status == "open" && joined.positive? && group_class.weather_stopped_at.nil? &&
        now >= group_class.starts_at && now < group_class.ends_at
    end

    # For the coach: "Weather stopped the class at 8:20 am. 30 min counts as played, so each student
    # pays S$25."; nil when weather didn't stop it.
    def self.line(group_class) = said(group_class, "each student pays", "nobody is charged")

    # The same for an account with this many places in it: "... so you pay S$25."
    def self.student_line(group_class, places)
      said(group_class, places > 1 ? "for each place you pay" : "you pay", "you aren't charged")
    end

    def self.said(group_class, pays, free)
      return unless group_class.weather_stopped_at

      played = group_class.weather_played_minutes
      stopped = "Weather stopped the class at #{Copy.time(group_class.weather_stopped_at)}."
      return "#{stopped} Nothing was played, so #{free}." if played.zero?

      counts = played == group_class.duration_minutes ? "The whole class" : Copy.duration(played)
      "#{stopped} #{counts} counts as played, so #{pays} #{Copy.money(Price.final_cents(group_class))}."
    end
    private_class_method :said

    def initialize(group_class, now:)
      @class = group_class
      @now = now
    end

    # The "When did weather stop play?" sheet: how time is rounded, and the times play could have stopped, each
    # with what it means: {stopped_at, label, played_minutes, unplayed_minutes, button, lines}.
    def options
      check_open!
      { step_line: Weather.step_line(@class.weather_step_minutes, "class"), stop_times: stop_times.map { stop_time(_1) } }
    end

    def report(stopped_at:)
      CoachLock.with(@class.coach_profile) do
        @class.reload
        check_open!
        stop = stop_times.find { _1[:stopped_at] == stopped_at }
        raise Requests::Refused.new("invalid_time", Copy.refusal("invalid_time")) unless stop

        @class.update!(weather_stopped_at: stop[:stopped_at], weather_played_minutes: stop[:played_minutes])
        tell
      end
    end

    private

    def check_open!
      return if self.class.open?(@class, joined: @class.joined, now: @now)

      raise Requests::Refused.new("not_reportable", Copy.refusal("class_not_reportable"))
    end

    def stop_times = Weather.stop_times(@class, now: @now, step_minutes: @class.weather_step_minutes)

    def stop_time(stop)
      label = Copy.time(stop[:stopped_at])
      { stopped_at: stop[:stopped_at].in_time_zone.iso8601, label: label, played_minutes: stop[:played_minutes],
        unplayed_minutes: stop[:unplayed_minutes], button: "Weather stopped play at #{label}", lines: lines(stop[:played_minutes]) }
    end

    # "30 min counts as played. Each student pays S$25 instead of S$50.", "You earn S$69.30 instead of
    # S$141.60.", "No credit is given for the rest."
    def lines(played)
      return [ "Nothing was played, so nobody is charged.", "You earn nothing for this class." ] if played.zero?
      if played == @class.duration_minutes
        return [ "The whole class counts as played, so each student pays #{Copy.money(full)}.", "Your earnings don't change." ]
      end

      [ "#{Copy.duration(played)} counts as played. Each student pays #{Copy.money(Price.due_cents(@class, full, played))} instead of #{Copy.money(full)}.",
        ("Anyone who cancelled late pays for the same time." if paid_for.any?(&:late?)),
        "You earn #{Copy.money(earned(played))} instead of #{Copy.money(earned(@class.duration_minutes))}.",
        "No credit is given for the rest." ].compact
    end

    def full = @full ||= Price.cents(@class, @class.counted)
    def paid_for = @paid_for ||= @class.places.paid_for.to_a

    def earned(played)
      paid_for.sum { Fees.coach_receives_cents(Price.due_cents(@class, _1.late? ? _1.late_charge_cents : full, played)) }
    end

    def tell
      @class.places.paid_for.includes(:learner, :payer).order(:created_at, :id).each do |place|
        Notify.record(user: place.payer, kind: "class_weather_stopped",
                      data: GroupClasses.place_data(place).merge(
                        coach_name: @class.coach_profile.user.name, stopped_at: @class.weather_stopped_at.in_time_zone.iso8601,
                        played_minutes: @class.weather_played_minutes, amount_cents: Price.place_cents(place)
                      ))
      end
    end
  end
end
