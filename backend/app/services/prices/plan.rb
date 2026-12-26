module Prices
  # What a new hourly rate for one of the coach's sports would do, before anything changes (spec,
  # "Recurring lessons" and "Coach set-up, 7 Dec 2026"). The rate is for new bookings at once. The
  # coach picks the recurring classes it also reaches: all, some or none (applies_to). For each
  # class it is a rise, a drop or no change against that class's own rate: a rise starts on the
  # earliest day 14 days or more after the students are told, or on a later day the coach picks
  # (starts_on); a drop reaches the class's next lesson at once. One-off lessons already booked, and
  # lesson links already sent, keep their price.
  #
  # params: hourly_rate_cents, and applies_to, series_ids (for some_series) and starts_on
  # ("YYYY-MM-DD"). Any of them that isn't allowed raises Requests::Refused. With shown, the list as the coach saw it
  # (Preview), all_series is the weekly lessons on it: one that began since is named, not changed (unlisted).
  class Plan
    KINDS = { 1 => "rise", -1 => "drop", 0 => "same" }.freeze

    TOKENS = "|".freeze

    # previous_rate_cents: the sport's rate when the plan was made, kept once the new one is saved.
    attr_reader :coach_sport, :rate_cents, :previous_rate_cents, :applies_to, :earliest_rise_on, :rises_from

    def initialize(coach_profile, coach_sport, params, now:)
      @coach = coach_profile
      @coach_sport = coach_sport
      @previous_rate_cents = coach_sport.hourly_rate_cents
      @now = now
      @rate_cents = read_rate(params[:hourly_rate_cents])
      @applies_to = params[:applies_to].presence&.to_s || "new_bookings"
      refuse("price_applies_to") unless PriceChange::APPLIES_TO.include?(@applies_to)
      @shown = params[:shown].presence&.to_s&.split(TOKENS)
      @earliest_rise_on = PriceChange.earliest_rise_on(now)
      @chosen_ids = @applies_to == "some_series" ? read_series_ids(params[:series_ids]) : []
      @rises_from = read_starts_on(params[:starts_on]).in_time_zone
    end

    def sport_name = @coach_sport.sport.name

    # A rise for new bookings, which the students of one-off lessons already booked are told of.
    def rise_for_new_bookings?
      previous_rate_cents.present? && rate_cents > previous_rate_cents
    end

    # The coach's running recurring classes for the sport, by weekday and time. A rise that has started is the class's
    # rate by now, whether or not the nightly job has run; not saved here.
    def series
      @series ||= RecurringSeries.where(coach_profile: @coach, sport_id: @coach_sport.sport_id, status: "active")
                                 .includes(:learner, :payer).order(:weekday, :start_minute, :created_at)
                                 .each { _1.settle_rate(@now) }.to_a
    end

    # The recurring classes the change reaches.
    def chosen
      case applies_to
      when "all_series" then series - unlisted
      when "some_series" then series.select { @chosen_ids.include?(_1.id) }
      else []
      end
    end

    # The list as it is now, to send back with the change (Shown): each class with what the new rate does to it.
    def shown = series.map { token(_1) }.join(TOKENS)

    # The classes "all" would change but doesn't, because they weren't on the list the coach saw.
    def unlisted
      return [] unless @shown && applies_to == "all_series"

      listed = @shown.map { _1.split(":").first }
      series.reject { listed.include?(_1.id) || kind(_1) == "same" }
    end

    # The classes the change does something to. Those waiting for this same rise, or at this rate already, are left as
    # they are, also when it is sent again after a lost answer.
    def changed
      @changed ||= chosen.reject { waiting?(_1) || (kind(_1) == "same" && !_1.next_rate_cents) }
    end

    # Refuses when the new rate would do something else to one of them than the list said.
    def check_shown!
      return if @shown.nil? || changed.all? { @shown.include?(token(_1)) }

      raise ::Requests::Refused.new(Shown::CODE, Copy.refusal("price_does_other"))
    end

    # The recurring classes cheaper than the new rate that it doesn't reach: they keep their price.
    def kept
      (series - chosen).select { kind(_1) == "rise" }
    end

    # "rise", "drop" or "same": the new rate against the series' own rate.
    def kind(series)
      KINDS.fetch(rate_cents <=> series.rate_cents)
    end

    # Told already: the series waits for this rate from this day.
    def waiting?(series, from = rises_from)
      series.next_rate_cents == rate_cents && series.next_rate_from == from
    end

    # One-off lessons still to come, booked or asked for: they keep their price.
    def one_off_lessons
      @one_off_lessons ||= Lesson.where(coach_profile: @coach, sport_id: @coach_sport.sport_id, recurring_series_id: nil,
                                        status: %w[waiting_for_coach confirmed])
                                 .where("starts_at > ?", @now).includes(:payer).order(:starts_at).to_a
    end

    private

    def token(series) = [ series.id, kind(series), series.rate_cents, series.next_rate_cents, series.next_rate_from&.to_i ].join(":")

    def read_rate(value)
      cents = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
      refuse("invalid_rate") unless cents && CoachSport.rate_range.cover?(cents)
      cents
    end

    def read_starts_on(value)
      return earliest_rise_on if value.blank?

      date = Date.iso8601(value.to_s)
      raise Date::Error if date < earliest_rise_on && !saved_already?(date.in_time_zone)

      date
    rescue ArgumentError
      raise ::Requests::Refused.new("rise_date", Copy.rise_date(earliest_rise_on))
    end

    # This same rise, pressed again after midnight because its answer was lost: the coach's rate and every lesson it
    # reaches have it already, so it changes nothing. Its students were told 14 days before.
    def saved_already?(from)
      from > @now && previous_rate_cents == rate_cents && chosen.any? { waiting?(_1, from) } &&
        chosen.all? { waiting?(_1, from) || (kind(_1) == "same" && !_1.next_rate_cents) }
    end

    def read_series_ids(value)
      ids = Array(value).map(&:to_s).uniq
      refuse("price_series") if ids.empty? || (ids - series.map(&:id)).any?
      ids
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
