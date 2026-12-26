module LessonLinks
  # What New lesson shows about a time before the link is sent (spec, "Lesson links and Invite: answers
  # of 7 Dec 2026"). A confirmed lesson, a week an active series holds, or a holiday stops the link
  # (the refusals of Requests::TimeCheck). A time outside the coach's weekly hours, or busy in their
  # Google Calendar, only warns: the coach is choosing. Other links and requests waiting for the time
  # don't count: whoever confirms first gets it. For a series, its first 4 weeks are checked: the
  # first must be free, a later week another series holds stops it, and a later week that is taken or
  # on holiday is skipped (said in the warnings).
  #
  # Those 4 weeks can't show a weekly lesson: its weeks there are lessons already made, and the one that was
  # cancelled or moved is free. So the time is also looked up past every lesson made (held_every_week).
  # A weekly lesson that has it for good refuses anything else weekly (held_by_series). One that has it only for
  # some weeks, because it was moved there for a while, refuses a weekly class, which would take those weeks from
  # the student; for another weekly lesson they are skipped (Requests::AcceptSeries).
  #
  # Nothing else weekly can share a weekly class's time (spec, "Weekly classes", 8 Dec 2026), for a
  # weekly lesson and a second weekly class alike. When the class's first date is still ahead, it
  # runs in the weeks before and stops there: ends_on is its last date, and a warning says the dates,
  # how many lessons that is, and why. With no room before the class it is refused (held_by_class).
  class Check
    WEEKS_CHECKED = Series::Extend::AHEAD_DAYS / 7

    # The form sends the place it has so far with the time (place_chosen_by, place_id), so the price
    # can include the distance charge.
    def self.for_params(coach_profile, params, now:)
      student_picks = params[:place_chosen_by] == "student"
      place = Place.find_by(id: params[:place_id].to_s.presence) unless student_picks
      new(Form.new(coach_profile, params, now: now, time_only: true),
          quote: Surcharges.quote(coach_profile, place), student_picks: student_picks).call
    end

    # The distance charge the lesson would have (Surcharges::Quote).
    attr_reader :quote

    # until_date: a weekly class's end date, when it has one: weeks after it aren't checked.
    # noun: what the warnings call it, "lesson" or "class".
    # quote: the distance charge for the lesson's place (none for a class); student_picks: the
    # place is left to the student, which the line under the price then says.
    def initialize(form, until_date: nil, noun: "lesson", quote: Surcharges.none(:no_tiers), student_picks: false)
      @quote = quote
      @student_picks = student_picks
      @form = form
      @coach = form.coach
      @until_date = until_date
      @noun = noun
    end

    # { refusal: nil or { code:, message: }, warnings: [String], price:, price_line:, price_line_opens:, hourly_rate_cents:,
    #   usual_hourly_rate_cents:, ends_on:, shown: } (price: what the student pays for a lesson, the distance
    #   charge included, and price_line says whether there is one; price_line_opens is "trips_start" when it
    #   sends the coach there; the rate the price is at, and the
    #   coach's rate for the sport; ends_on: the last date when it stops for a weekly class, else nil)
    def call
      warnings = []
      refusal = refusal_or_skipped_weeks(warnings)
      warnings << stops_line(skipped: warnings.size) if refusal.nil? && ends_on
      warnings.concat(declines_line) if refusal.nil? && @form.repeats && @noun == "class"
      warnings.unshift(Copy.calendar_busy(google: CalendarConnection.all_google?([ @coach.user ]))) if calendar_busy?
      warnings.unshift(Copy.refusal("outside_hours")) if outside_hours?
      { refusal: refusal, warnings: warnings, price: Copy.money(@form.price_cents + @quote.cents),
        price_line: [ Copy.surcharge_form_line(@quote, student_picks: @student_picks), least_line ].compact.join(" "),
        price_line_opens: ("trips_start" if @quote.why == :no_start),
        hourly_rate_cents: @form.rate_cents, usual_hourly_rate_cents: @form.usual_rate_cents,
        ends_on: (ends_on&.iso8601 unless refusal), shown: (shown unless refusal) }
    end

    # What a lesson costs (a class's form has its own prices), the weeks the warnings name as skipped and the last date:
    # sent back with the form (Shown).
    def shown = [ *price_cents, *(weeks - free_weeks).map(&:to_i), *ends_on&.iso8601 ].join("-")

    # Refuses to make a lesson or class at another price, or with other weeks, than the form said.
    def refuse_other!(sent)
      other_price = price_cents && sent.to_s.split("-").first != price_cents.to_s
      Shown.check!(sent&.to_s, shown, other_price ? Copy.refusal("lesson_costs_other") : Copy.other_weeks(@noun))
    end

    # Why the time can't be had, {code:, message:}, or nil.
    def refusal = refusal_or_skipped_weeks([])

    # The weeks a series link makes lessons for now: the first 4 whose time is free (Create).
    def free_weeks
      weeks.select { free?(_1) }
    end

    def weeks
      count = @form.repeats ? WEEKS_CHECKED : 1
      all = Array.new(count) { |i| @form.starts_at + (7 * i).days }
      last_on = [ @until_date, ends_on ].compact.min
      last_on ? all.select { _1.in_time_zone.to_date <= last_on } : all
    end

    # The last date of a weekly lesson or class that stops where one of the coach's weekly classes
    # starts, or nil: no class is met, or it is refused.
    def ends_on
      ahead = class_ahead
      @weekly_starts[ahead.weeks_before - 1].in_time_zone.to_date if ahead&.room?
    end

    private

    def price_cents = (@form.price_cents + @quote.cents unless @noun == "class")

    # The coach is told when the price is under the lowest card payment (spec, "Telling people about the
    # minimum charge").
    def least_line
      cents = @form.price_cents + @quote.cents
      charged = Fees.now.charge_cents(cents)
      "#{Copy.least_payment(Fees.now)}, so a student who pays by card is charged #{Copy.money(charged)}." if charged > cents
    end

    def refusal_or_skipped_weeks(warnings)
      ahead = class_ahead
      return { code: "held_by_class", message: Copy.held_by_class(ahead.class_series) } if ahead && !ahead.room?

      held = held_every_week
      return held if held

      weeks.each_with_index do |starts_at, i|
        Requests::TimeCheck.refuse_unless_free!(@coach, starts_at, starts_at + @form.duration_minutes.minutes)
      rescue Requests::Refused => e
        return { code: e.code, message: e.message } if i.zero? || e.code == "held_by_series"

        day = Copy.day(starts_at)
        warnings << (e.code == "on_holiday" ? "You're on holiday on #{day}, so that week is skipped." : "#{day} is taken, so that week is skipped.")
      end
      nil
    end

    # The refusal when one of the coach's weekly lessons holds the time of this weekly lesson or class, or nil.
    # By the last week looked at every weekly lesson is back in its weekly pattern, or this one has ended.
    def held_every_week
      return unless @form.repeats

      holds = Series::Holds.checker(@coach)
      length = @form.duration_minutes.minutes
      first_on = @form.starts_at.in_time_zone.to_date
      last_on = [ [ first_on, holds.settled_on ].compact.max + Series::Clash::SETTLED_MARGIN_DAYS, @until_date, ends_on ].compact.min
      starts = (first_on..last_on).step(7).map { @form.starts_at + (_1 - first_on).to_i.days }
      series, week = holds.held(starts.last, starts.last + length) if starts.any?
      return { code: "held_by_series", message: Copy.held_every_week(series, week.starts_at) } if series
      return unless @noun == "class"

      series = starts.lazy.filter_map { holds.holder(_1, _1 + length) }.first
      { code: "held_by_series", message: Copy.held_by_series(series) } if series
    end

    # What one of the coach's weekly classes does to this weekly lesson or class (Series::Clash::
    # ClassAhead), or nil when it meets none. Its weekly starts are checked far enough to meet a
    # class that hasn't started yet, or to the end date.
    def class_ahead
      return @class_ahead if defined?(@class_ahead)

      @class_ahead = find_class_ahead
    end

    def find_class_ahead
      return unless @form.repeats

      checker = GroupClasses::WeeklyHolds.checker(@coach)
      return unless checker.any?

      first_on = @form.starts_at.in_time_zone.to_date
      last_on = [ checker.check_until(first_on), @until_date ].compact.min
      @weekly_starts = (first_on..last_on).step(7).map { @form.starts_at + (_1 - first_on).to_i.days }
      Series::Clash.class_ahead(checker, @weekly_starts, @form.duration_minutes.minutes)
    end

    # A weekly class holds its time at once, so the requests waiting for it are declined
    # (GroupClasses::HoldWeeks): the coach reads whose before making it. [] when there are none.
    def declines_line
      names = GroupClasses::HoldWeeks.asking(@coach, free_weeks, @form.duration_minutes.minutes, now: @form.now)
      [ Copy.declines(names, "class", "Creating the class") ].compact
    end

    # "This weekly lesson runs from Wed 16 Dec to Wed 24 Feb, 11 lessons. It stops there because
    # your weekly class Beginners' clinic has this time from Wed 3 Mar." skipped: how many of its
    # first weeks are skipped as taken; a later week in one of the coach's holidays isn't counted
    # either.
    def stops_line(skipped:)
      ahead = class_ahead
      starts = @weekly_starts.first(ahead.weeks_before)
      count = starts.size - skipped - holiday_weeks(starts.drop(WEEKS_CHECKED))
      "This weekly #{@noun} runs #{Copy.run(starts.first, starts.last, count, @noun)}. " +
        Copy.stops_for_class(ahead.class_series, @weekly_starts[ahead.weeks_before])
    end

    def holiday_weeks(starts)
      return 0 if starts.empty?

      length = @form.duration_minutes.minutes
      holidays = CoachHoliday.where(coach_profile: @coach)
                             .where("starts_on <= ? AND ends_on >= ?", (starts.last + length).in_time_zone.to_date, starts.first.in_time_zone.to_date).to_a
      starts.count { |at| holidays.any? { Overlap.overlaps?(_1.starts_on.in_time_zone, (_1.ends_on + 1).in_time_zone, at, at + length) } }
    end

    def free?(starts_at)
      Requests::TimeCheck.refuse_unless_free!(@coach, starts_at, starts_at + @form.duration_minutes.minutes)
      true
    rescue Requests::Refused
      false
    end

    def outside_hours? = Requests::CustomTime.outside_hours?(@coach, @form.starts_at, @form.ends_at)

    def calendar_busy?
      ends_at = @form.ends_at
      CalendarBusyBlock.where(user_id: @coach.user_id).where("starts_at < ? AND ends_at > ?", ends_at, @form.starts_at)
                       .any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, @form.starts_at, ends_at) }
    end
  end
end
