module Student
  # The page where a student picks another time for a skipped week, hicoach.app/home/weeks/<id>
  # (spec, "Picking another time for a skipped week", 9 Dec 2026): why the week has no lesson, the
  # suggestions first (the nearest free times on the skipped day, then the same time on other days:
  # Suggestions::OtherTimes), then every free time of the coach's as long as the weekly lesson, day
  # by day for the next 4 weeks, not sooner than the coach's minimum notice. The student ticks one or
  # more, up to the coach's limit (SkippedWeeks::Ask.limit), and the coach accepts one or declines. What the ones
  # ticked cost is said by the button (amounts).
  # Every sentence is written here; the view shows it as given.
  class SkippedWeekPage
    Day = MovePage::Day
    Slot = MovePage::Slot

    def self.path(week) = "/home/weeks/#{week.id}"

    # Why the week has no lesson, as the end of a sentence: "Daniel is away." / "Chloe is on holiday."
    # A week stays skipped when the coach removes the holiday, or moves its dates, less than 24 hours before it.
    def self.reason(week, user)
      coach = Copy.first_name(week.series.coach_profile.user.name)
      learner = week.series.learner
      case week.reason
      when "holiday" then "#{coach} #{away_still?(week) ? 'is away' : 'had planned to be away'}."
      when "student_holiday" then learner.user_id == user.id ? "you're on holiday." : "#{Family.first_name(learner.name, user)} is on holiday."
      when "taken" then "#{coach}'s time was taken."
      when "coach" then "#{coach} skipped this week."
      else "the week was skipped."
      end
    end

    def self.away_still?(week)
      starts_at = week.record.usual_starts_at
      week.record.coach_holiday&.covers?(starts_at, starts_at + week.series.duration_minutes.minutes)
    end
    private_class_method :away_still?

    # The times ticked, as the form sends them (ISO 8601): a Time for each, nil for one that can't be
    # read (SkippedWeeks::Ask refuses it). A time ticked both among the suggestions and on its day is
    # one time.
    def self.times_sent(values)
      Array(values).first(50).map do |value|
        Time.zone.iso8601(value) if value.is_a?(String)
      rescue ArgumentError
        nil
      end.uniq
    end

    # What the lesson's page says once the request is sent.
    def self.sent_notice(lesson, phone: true)
      coach = Copy.first_name(lesson.coach_profile.user.name)
      "#{coach} has your request. #{AnswerLine.words(coach, phone: phone)}"
    end

    attr_reader :week

    def initialize(week, user, now:)
      @week = week
      @user = user
      @now = now
      @busy = BusyTimes.new(user, now: now)
      @series = week.series
      @coach = @series.coach_profile
    end

    def coach_first_name = Copy.first_name(@coach.user.name)
    def path = self.class.path(@week)
    def title = "Pick another time for #{Copy.day(@week.starts_at)}"

    # "Chloe's weekly lesson with Daniel has no lesson on Sat 26 Dec at 11:00 am: Daniel is away."
    def intro_lines
      whose = @series.learner.user_id == @user.id ? "Your" : "#{Family.first_name(@series.learner.name, @user)}'s"
      [ "#{whose} weekly lesson with #{coach_first_name} has no lesson on #{Copy.day(@week.starts_at)} at " \
        "#{Copy.time(@week.starts_at)}: #{self.class.reason(@week, @user)}",
        pick_line,
        "The lesson costs #{price}, as the weekly lesson does. You can pick until #{Copy.day(@week.pick_by)}." ]
    end

    # One time only: the form shows round buttons instead of tick boxes.
    def one_time? = limit == 1

    # The suggested times, nearest first: at most 3 on the skipped day, then the same time on other days. None on a day
    # the student is away.
    def suggestions
      @suggestions ||= Suggestions::OtherTimes.new(@coach, starts_at: @week.starts_at, ends_at: @week.ends_at,
                                                           dates: StudentHolidays.at_home(dates, @series.learner, @coach),
                                                           now: @now, diary: diary, travel_minutes: @coach.travel_minutes).call
                                              .select { _1.starts_at >= earliest }
                                              .map { slot(Copy.day_time(_1.starts_at), _1.starts_at) }
    end

    SUGGESTED_LABEL = "Suggested".freeze
    def suggestions_label = SUGGESTED_LABEL

    # Every day with a free time, earliest first.
    def days
      @days ||= dates.filter_map do |date|
        slots = Coach::FreeSlots.new(@coach, date: date, length_minutes: @series.duration_minutes, now: @now, diary: diary,
                                             travel_minutes: @coach.travel_minutes, step_minutes: Coach::FreeSlots::STUDENT_STEP).call[:slots]
        times = slots.select { _1[:state] == "free" }.map { Time.iso8601(_1[:starts_at]).in_time_zone }.select { _1 >= earliest }
        next if times.empty?

        Day.new(label: Copy.day(date), slots: times.map { slot(Copy.time(_1), _1) })
      end
    end

    # What asking costs from a start on: shown_cents, which goes back with the request (spec, "Charging and credits",
    # 13), and line, what the page says by the button. The other parent, whose page has the price already (intro_lines),
    # reads only who pays for a time past free cancelling, and nothing of the payer's card, credit or package.
    Amount = Data.define(:from, :shown_cents, :line)

    # Earliest first: a request goes by the last one that isn't after its earliest time. Empty while payments are off,
    # when no card pays.
    def amounts
      return [] unless Payments.on?

      starts = (suggestions + days.flat_map(&:slots)).map { Time.zone.iso8601(_1.value) }.uniq.sort
      starts.slice_when { |before, after| kind_of_time(before) != kind_of_time(after) }.map { |same, *| amount(same) }
    end

    def busy_line = MovePage.busy_line(days, @busy)

    def none_line
      "#{coach_first_name} has no free times before #{Copy.day(dates.last + 1)}. Message #{coach_first_name} to find a time."
    end

    def chat_path = "/chat/#{@coach.slug}"
    def message_label = "Message #{coach_first_name}"
    def note_label = "Note for #{coach_first_name} (optional)"
    def note_max = SkippedWeeks::Ask::NOTE_MAX
    def button = "Ask #{coach_first_name}"
    def back_label = "Back to your lessons"

    # The most times one request can offer.
    def limit = SkippedWeeks::Ask.limit(@coach)

    private

    def slot(label, time)
      Slot.new(label: label, value: time.in_time_zone.iso8601, note: nil, busy: @busy.at?(time, time + @series.duration_minutes.minutes))
    end

    def earliest = SkippedWeeks::Ask.earliest(@coach, @now)
    def dates = @now.in_time_zone.to_date..SkippedWeeks::Ask.last_date(@now)
    def diary = @diary ||= Coach::FreeSlots::Diary.new(@coach, from: dates.first, to: dates.last)

    def held_now?(starts_at) = starts_at <= @now + Lessons::Payment::HOLD_DAYS_BEFORE.days

    def late?(starts_at) = @series.cancellation_window_closes_before(starts_at) < @now
    def kind_of_time(starts_at) = [ held_now?(starts_at), late?(starts_at), @series.rate_for(starts_at) ]

    def amount(starts_at)
      ask = SkippedWeeks::Ask.new(@user, @week, times: [ starts_at ], now: @now)
      payment = ask.payment
      mine = ask.pays?
      lines = [ (money_line(payment, held: held_now?(starts_at)) if mine), late_line(payment, mine: mine),
                RenewalLine.words(ask.renewals, coach_first_name, card_minutes: payment.card_minutes), (Copy.least_line(payment) if mine && payment.raised?) ]
      Amount.new(from: starts_at.iso8601, shown_cents: ask.shown_cents, line: lines.compact.join(" ").presence)
    end

    # The booking page's words for a time already past free cancelling; nil for one that isn't, or costs nothing.
    def late_line(payment, mine:)
      return if CancelLine.late([ payment.lesson ], now: @now).zero?

      CancelLine.late_time(@series, several: !one_time?, booked: "once #{coach_first_name} accepts",
                                    pays: mine ? "you pay" : "#{Copy.first_name(@series.payer.name)} pays")
    end

    # "S$80 is held on your card, not taken."; "S$80 is paid by card." for a time more than 6 days ahead, held later;
    # with the credit it uses first. nil when it costs nothing.
    def money_line(payment, held:)
      return ("Paid with your credit." if payment.credit_minutes.positive?) if payment.card_cents.zero?

      [ ("#{Copy.duration(payment.credit_minutes)} of your credit is used." if payment.credit_minutes.positive?),
        "#{Copy.money(payment.card_cents)} is #{held ? 'held on your card, not taken' : 'paid by card'}." ].compact.join(" ")
    end

    # "S$80"; "S$80, or S$90 if every time you pick is on or after Fri 1 Jan" when a price rise starts among the times
    # offered (the lesson takes the rate of its earliest time, and keeps it when the coach accepts a later one:
    # SkippedWeeks::Ask); "S$80 plus a S$10 distance charge".
    def price
      now, later = [ earliest, dates.last.end_of_day ].map { price_cents(_1) }
      from = Copy.day(@series.next_rate_from) if later != now
      [ Copy.money(now), (", or #{Copy.money(later)} #{one_time? ? "for a time from #{from}" : "if every time you pick is on or after #{from}"}," if from),
        (" plus a #{Copy.money(@series.surcharge_cents)} distance charge" if @series.surcharge_cents.positive?) ].join.chomp(",")
    end

    def price_cents(starts_at) = PromoCodes::Price.week_cents(@series, @week.usual_starts_at, @series.duration_minutes, rate_at: starts_at)

    def pick_line
      if one_time? then "Pick a time that suits you. #{coach_first_name} accepts it, or declines."
      elsif limit < SkippedWeeks::Ask::MAX_TIMES then "Pick up to #{limit} times that suit you. #{coach_first_name} accepts one of them, or declines."
      else "Pick one or more times that suit you. #{coach_first_name} accepts one of them, or declines."
      end
    end
  end
end
