module Coach
  # Travel in "Earnings", once a month for each coach (Decided, Joshua, 11 Dec 2026): Google Maps is
  # asked only when the coach taps "Work out my travel". The figures are never kept, so the app shows
  # them until it is closed. A look is given back when Google couldn't be asked.
  class TravelOnce
    # This month's look is used.
    class Used < StandardError; end

    # The same figures can be asked for again this soon, in case the answer never reached the app.
    AGAIN = Trips::KEPT_FOR

    def initialize(coach_profile, period: nil, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
      @travel = Travel.new(coach_profile, period: period, now: @now)
    end

    # {period, ready, line, opens, figures: nil}: whether the coach can ask now, and what to say about it. opens:
    # "trips_start" when line sends the coach there, else nil.
    def call
      { period: period.key, ready: @travel.why_not.nil? && open?, line: @travel.why_not || (open? ? open_line : used_line),
        opens: ("trips_start" if @travel.no_start?), figures: nil }
    end

    # The same with the figures (Travel#call). Raises Used, Trips::Unavailable or Trips::NoneLeft.
    def look!
      return call if @travel.why_not

      mine = claim
      { period: period.key, ready: false, line: "You can do this again from #{next_month}. The figures go when you close the app.", opens: nil,
        figures: @travel.call }
    rescue Trips::Unavailable, Trips::NoneLeft
      mine&.destroy!
      raise
    end

    private

    def period = @travel.period
    def month = @now.to_date.beginning_of_month
    def next_month = (month >> 1).strftime("%-d %B")
    def look = @coach.travel_looks.find_by(month: month)
    def open? = look.nil? || again?(look)
    def again?(look) = look.period == period.key && look.looked_at > @now - AGAIN

    # Uses this month's look: the new row, or nil when the same look is only asked for again.
    def claim
      look = self.look
      return @coach.travel_looks.create!(month: month, period: period.key, looked_at: @now) if look.nil?

      raise Used unless again?(look)
    rescue ActiveRecord::RecordNotUnique
      raise Used
    end

    def open_line = "For #{period.title.sub(/\ALast/, 'the last').sub(/\AAll/, 'all')}. You can do this once a month, and the figures go when you close the app."
    def used_line = "You worked out your travel on #{look.looked_at.in_time_zone.strftime('%-d %b')}. You can do it again from #{next_month}."
  end
end
