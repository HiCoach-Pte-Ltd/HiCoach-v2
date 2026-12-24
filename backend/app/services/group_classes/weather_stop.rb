module GroupClasses
  # Weather stops a class partway (spec, "Paying for a class", Joshua, 11 Dec 2026): the coach says
  # when, and each student pays only for the time played, rounded up to the weather step the class
  # was made with (Weather.played_minutes). No credit is given, unlike for a lesson. The class keeps
  # its time, and is charged for when it would have ended (Settle). Each payer is told
  # (class_weather_stopped). A student who pays monthly gets nothing back (spec, "Monthly subscriptions").
  #
  # It can be reported once, while the class is on and somebody is in it. Refused
  # (Requests::Refused): not_reportable, and invalid_time for a time that isn't one offered. A student can report it
  # too (Weather::StudentReport): while that waits the coach answers it instead, and a yes stops the class the same
  # way (agree).
  class WeatherStop
    def self.open?(group_class, joined:, now:)
      group_class.status == "open" && joined.positive? && group_class.weather_stopped_at.nil? &&
        now >= group_class.starts_at && now < group_class.ends_at && !group_class.missed_by_coach? && group_class.waiting_weather_report.nil?
    end

    # For the coach: "Weather stopped the class at 8:20 am. 30 min counts as played, so each student
    # pays S$25."; nil when weather didn't stop it.
    def self.line(group_class)
      return unless group_class.weather_stopped_at
      return said(group_class, "each student pays", "nobody is charged") if group_class.shown_places.none? { _1.monthly && _1.status == "confirmed" }

      said(group_class, "each student who pays for each class pays", "nobody is charged for it") + " Students who pay monthly get nothing back."
    end

    # The same for an account with these places in it: "... so you pay S$25.", or in a week a paid month covers
    # "Weather stopped the class at 8:20 am. You pay monthly, so nothing comes back for it.", naming the other
    # parent when that is who pays. While a report that the coach didn't show up waits, "... so you pay S$25, unless
    # Daniel didn't show up."
    def self.student_line(group_class, places, user)
      each = places.reject(&:monthly)
      unless_missed = ", unless #{Copy.first_name(group_class.coach_profile.user.name)} didn't show up" if each.any? { _1.no_show_report&.answerable? }
      # Someone who cancelled late pays the price their place had then, not what those in the class pay.
      cents = Price.place_cents(each.first) if each.any?
      mine = each.count { _1.payer_id == user.id }
      return said(group_class, mine > 1 ? "for each place you pay" : "you pay", "you aren't charged", cents, but: unless_missed) if mine.positive?

      other = Copy.first_name(each.first.payer.name) if each.any?
      return said(group_class, "#{other} pays", "#{other} isn't charged", cents, but: unless_missed) if other

      return unless group_class.weather_stopped_at

      payer = places.first.month_payer
      pays = payer.nil? || payer == user ? "You pay" : "#{Copy.first_name(payer.name)} pays"
      "#{stopped_line(group_class)} #{pays} monthly, so nothing comes back for it."
    end

    def self.stopped_line(group_class) = "Weather stopped the class at #{Copy.time(group_class.weather_stopped_at)}."

    def self.said(group_class, pays, free, cents = Price.final_cents(group_class), but: nil)
      return unless group_class.weather_stopped_at

      played = group_class.weather_played_minutes
      stopped = stopped_line(group_class)
      return "#{stopped} Nothing was played, so #{free}." if played.zero?

      counts = played == group_class.duration_minutes ? "The whole class" : Copy.duration(played)
      "#{stopped} #{counts} counts as played, so #{pays} #{Copy.money(cents)}#{but}."
    end
    private_class_method :said, :stopped_line

    def initialize(group_class, now:)
      @class = group_class
      @now = now
    end

    # The "Weather stop" sheet: how time is rounded, and the times play could have stopped, each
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

        stop!(stop[:stopped_at], stop[:played_minutes])
      end
    end

    # The coach agreed to a student's report, or didn't answer it in time (Weather::AnswerStudentReport, which holds
    # the lock). One made before the start counts nothing as played.
    def agree(report) = stop!(report.stopped_at || @class.starts_at, played_minutes(report))

    # What a student's report leaves as played.
    def played_minutes(report)
      report.before_start? ? 0 : Weather.played_minutes(@class, stopped_at: report.stopped_at, step_minutes: @class.weather_step_minutes)
    end

    # "30 min counts as played. Each student pays S$25 instead of S$50.", "You earn S$69.30 instead of
    # S$141.60.", "No credit is given for the rest."
    def lines(played)
      return monthly_lines(played) if monthly?
      return [ "Nothing was played, so nobody is charged.", "You earn nothing for this class." ] if played.zero?
      if played == @class.duration_minutes
        return [ "The whole class counts as played, so each student pays #{Copy.money(full)}.", "Your earnings don't change." ]
      end

      [ "#{Copy.duration(played)} counts as played. Each student pays #{Copy.money(Price.due_cents(@class, full, played))} instead of #{Copy.money(full)}.",
        ("Anyone who cancelled late pays for the same time." if paid_for.any?(&:late?)),
        "You earn #{Copy.money(earned(played))} instead of #{Copy.money(earned(@class.duration_minutes))}.",
        "No credit is given for the rest." ].compact
    end

    private

    def stop!(stopped_at, played)
      @class.update!(weather_stopped_at: stopped_at, weather_played_minutes: played)
      tell
    end

    def check_open!
      return if self.class.open?(@class, joined: @class.joined, now: @now)

      raise Requests::Refused.new("not_reportable", Copy.refusal("class_not_reportable"))
    end

    def stop_times = Weather.stop_times(@class, now: @now, step_minutes: @class.weather_step_minutes)

    def stop_time(stop)
      label = Copy.time(stop[:stopped_at])
      { stopped_at: stop[:stopped_at].in_time_zone.iso8601, label: label, played_minutes: stop[:played_minutes],
        unplayed_minutes: stop[:unplayed_minutes], button: "Weather stop at #{label}", lines: lines(stop[:played_minutes]) }
    end

    # With students in it who pay monthly: nothing changes for them.
    def monthly_lines(played)
      same = "Students who pay monthly get nothing back, and you still earn their share."
      each = if paid_for.empty? then nil
      elsif played.zero? then "Nothing was played, so students who pay for each class aren't charged."
      else
        "#{played == @class.duration_minutes ? 'The whole class' : Copy.duration(played)} counts as played. " \
          "Students who pay for each class pay #{Copy.money(Price.due_cents(@class, full, played))}."
      end
      before = earned(@class.duration_minutes)
      after = earned(played)
      [ each, same, after == before ? "Your earnings don't change." : "You earn #{Copy.money(after)} instead of #{Copy.money(before)}." ].compact
    end

    def monthly? = @class.places.confirmed.where(monthly: true).exists?
    def full = @full ||= Price.cents(@class, @class.counted)
    def paid_for = @paid_for ||= @class.places.paid_for.where(monthly: false).to_a

    # 0 for a class nothing of was played, except what comes from the students who pay monthly.
    def earned(played)
      monthly = @monthly ||= Monthly.coach_cents(@class)
      return monthly if played.zero?

      monthly + paid_for.sum { @class.fee.coach_receives_cents(Price.due_cents(@class, _1.late? ? _1.late_charge_cents : full, played)) }
    end

    def tell
      @class.places.paid_for.includes(:learner, :payer).order(:created_at, :id).each do |place|
        data = GroupClasses.place_data(place).merge(
          coach_name: @class.coach_profile.user.name, stopped_at: @class.weather_stopped_at.in_time_zone.iso8601,
          played_minutes: @class.weather_played_minutes, pays_monthly: place.monthly,
          amount_cents: (Price.place_cents(place) unless place.monthly)
        )
        [ place.payer, (place.month_payer if place.monthly) ].compact.uniq.each { Notify.record(user: _1, kind: "class_weather_stopped", data: data) }
      end
    end
  end
end
