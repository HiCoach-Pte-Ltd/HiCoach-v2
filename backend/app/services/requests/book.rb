module Requests
  # A student, or a parent, asks for lessons from the coach's booking page (spec, "Booking a
  # lesson" and "Student side, 8 Dec 2026": booking from the coach's booking page). They pick one
  # or more of the coach's free 1-hour times (shorter next to a lesson, when the coach has travel
  # time: Book.open_hours); times next to each other make one longer lesson. Each
  # lesson asked for waits for the coach (waiting_for_coach, created_via student_booking), who
  # accepts or declines each on its own (AcceptBooking, DeclineBooking). With "Repeat every week"
  # each becomes a weekly series request instead (AcceptSeries), which has no lesson until the
  # coach accepts. A request doesn't hold its time: others can ask for it until the coach accepts
  # one. The coach is told once for each (booking_requested, series_requested).
  #
  # The rate is the coach's hourly rate for the sport, and the coach's settings are kept as they
  # are now (cancellation window, weather step), like any booking. While payments are on the
  # person needs a saved card, and can't book while a lesson of theirs is still unpaid.
  #
  # The hold at booking (spec, "Charging and credits", 4: "a lesson booked closer than that is held
  # at booking"): while payments are on, each lesson asked for that starts within 6 days has its
  # price held on the card before the coach is told. A declined card books nothing: every lesson
  # of the request is removed, and any hold already placed for it is let go (card_declined). A bank
  # that wants to approve the hold with the person leaves the request with the coach, and the
  # person is sent to approve it (Result#approve; Payments::Approval). A weekly request has no
  # lesson yet, so its first lessons are held once the coach accepts (CardHoldsJob). The hold stays
  # while the request waits, and is let go when the request is declined, lapses or is taken back.
  #
  # The place (spec, "A place the student gives on the coach's booking page", 9 Dec 2026) is
  # optional. While place search works it is picked from Google's suggestions (place_ticket:
  # Places::Chosen), and every lesson asked for gets the coach's distance charge for it, which the
  # page showed before asking (place_charge_cents: a charge that has gone up since is refused,
  # book_charge_changed). A place only typed is then refused (place_pick); while place search
  # doesn't work it is typed as before and has no charge. With no place, the place is agreed with
  # the coach, whose change of place then sets the charge (Lessons::EditDetails).
  #
  # A group class (class_size; spec, "A student starts a class", Joshua, 8 and 11 Dec 2026): each lesson or
  # weekly request asked for is for a class of up to that many students instead, at the coach's usual
  # rates by class size (GroupClasses::UsualRates), and becomes one once the coach accepts
  # (GroupClasses::FromRequest). It needs a place, so friends know where to go. The distance charge is
  # split among the students, and the hold is for the most a place can cost.
  #
  # Refused (Requests::Refused): book_class_size (a size the coach has no rate for in the sport),
  # book_class_place, book_own_page, book_closed (the coach has no rate or no weekly
  # hours yet), book_sport, text_too_long, book_court, book_who, payment_owed, card_needed,
  # book_times (none, too many, or one that can't be read), book_too_long (more than 3 hours in a
  # row), slot_not_offered (a time that isn't free, is past the 4 weeks, or is sooner than the
  # coach's minimum notice), book_asked_already (a request of theirs already waits for that time),
  # card_declined, card_hold_unavailable (Airwallex couldn't be reached; nothing is booked),
  # place_pick, place_not_found, places_unavailable, link_distance_unmeasured, book_charge_changed.
  class Book
    HORIZON_DAYS = 28
    MAX_HOURS = 3
    MAX_TIMES = 12
    PLACE_MAX = LessonLinks::Form::PLACE_MAX
    NOTE_MAX = 300
    DETAIL_MAX = Places::Choice::DETAIL_MAX
    COURT_BOOKERS = Lesson::COURT_BOOKERS

    # lessons: the bookings made; series: the weekly requests made; approve: the first lesson whose
    # hold the person's bank wants to approve with them, or nil.
    Result = Data.define(:lessons, :series, :approve)

    # The last date the booking page offers.
    def self.last_date(now) = now.in_time_zone.to_date + HORIZON_DAYS

    # The earliest start that can be asked for: the coach's minimum notice from now.
    def self.earliest(coach_profile, now) = now + coach_profile.minimum_notice_hours.hours

    # The coach's sports that have a rate, by name.
    def self.coach_sports(coach_profile)
      coach_profile.coach_sports.includes(:sport).select(&:hourly_rate_cents).sort_by { _1.sport.name }
    end

    # Whether the coach takes bookings on the page: a sport with a rate, and weekly hours.
    def self.open?(coach_profile)
      coach_sports(coach_profile).any? && coach_profile.weekly_availabilities.exists?
    end

    # The class sizes a student can ask for in one of the coach's sports: those with a usual rate.
    def self.class_sizes(coach_sport) = (GroupClasses::UsualRates.for(coach_sport)&.sizes || []) - [ 1 ]

    # The times a student can ask for on the date, as [starts_at, ends_at]: the coach's free hours,
    # shortened by the coach's travel time, not sooner than the minimum notice. The page shows these
    # and a request is checked against them. diary: a Coach::FreeSlots::Diary covering the date.
    def self.open_hours(coach_profile, date, now:, diary:)
      Coach::FreeSlots.new(coach_profile, date: date, length_minutes: 60, now: now, diary: diary, travel_minutes: coach_profile.travel_minutes)
                      .hours_to_book.select { |starts_at, _| starts_at >= earliest(coach_profile, now) }
    end

    # What the form sends as learner_id for a child named on the form (child_name, child_birth_year).
    NEW_CHILD = "new".freeze

    # The login's children, by name (Children.of).
    def self.children_of(user) = Children.of(user)

    # times: the times picked: a Time for an hour from it, [starts_at, ends_at] for a shorter one, nil
    # for any that couldn't be read. learner_id: one of the login's children, blank for the person themself, or NEW_CHILD with the child's name and
    # birth year (Children.find_or_add: child_name, child_birth_year). place_ticket: the suggestion
    # picked for the place, with place_charge_cents, the distance charge the page showed for it;
    # location_detail: the optional "Court or meeting point" line. class_size: the most students, to start
    # a group class; blank for a lesson.
    def initialize(user, coach_profile, times:, now:, sport_id: nil, repeat: false, learner_id: nil,
                   child_name: nil, child_birth_year: nil, location_name: nil, court_booker: nil, note: nil,
                   place_ticket: nil, place_charge_cents: nil, place_session: nil, location_detail: nil, class_size: nil)
      @user = user
      @coach = coach_profile
      @times = Array(times)
      @now = now
      @sport_id = sport_id
      @repeat = ActiveModel::Type::Boolean.new.cast(repeat) || false
      @learner_id = learner_id.to_s.presence
      @child_name = child_name
      @child_birth_year = child_birth_year
      @location_name = location_name.to_s.squish.presence
      @place_ticket = place_ticket.to_s.presence
      @shown_charge_cents = place_charge_cents.to_s.to_i
      @place_session = place_session
      @location_detail = location_detail.to_s.squish.presence
      @court_booker = court_booker.to_s.presence
      @note = note.to_s.strip.presence
      @class_size = class_size.to_s.presence
    end

    def call
      refuse("book_own_page") if @coach.user_id == @user.id
      refuse("book_closed") unless self.class.open?(@coach)
      coach_sport = self.class.coach_sports(@coach).then { |list| list.one? && @sport_id.blank? ? list.first : list.find { _1.sport_id == @sport_id.to_s } }
      refuse("book_sport") unless coach_sport
      refuse("text_too_long") if (@location_name && @location_name.length > PLACE_MAX) || (@note && @note.length > NOTE_MAX)
      refuse("book_court") unless @court_booker.nil? || COURT_BOOKERS.include?(@court_booker)
      refuse("account_stopped") if BookingStop.stopped?(@user)
      refuse("payment_owed", "book_payment_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
      refuse("card_needed", "book_card_needed") if Payments.on? && @user.usable_card(@now.in_time_zone("Asia/Singapore").to_date).nil?
      @class_rates = class_rates!(coach_sport)
      # Before the coach's lock: reading the place can mean asking Google.
      @pick = pick!
      refuse("book_class_place") if @class_size && @location_name.nil?
      # So is reading the coach's Google Calendar again: a time they made busy a minute ago is refused.
      GoogleCalendar::BusyNow.read(@coach.user, now: @now)

      made = CoachLock.with(@coach) do
        runs = runs!
        learner = learner!
        refuse("book_asked_already") if runs.any? { asked_already?(_1, _2) }

        runs.map { |starts_at, ends_at| @repeat ? make_series(coach_sport, learner, starts_at, ends_at) : make_lesson(coach_sport, learner, starts_at, ends_at) }
      end
      # Outside the coach's lock: Airwallex can take seconds.
      approve = @repeat ? nil : hold(made)
      made.each { tell_coach(_1) }
      @repeat ? Result.new(lessons: [], series: made, approve: nil) : Result.new(lessons: made, series: [], approve: approve)
    end

    private

    # Holds the price of each lesson that starts within 6 days (BookingHolds); the first lesson whose
    # hold the bank wants to approve with the person, or nil.
    def hold(lessons) = BookingHolds.place!(lessons, coach: @coach, now: @now)

    # The coach's rates up to the class size asked for, as kept on the request; {} for a lesson.
    def class_rates!(coach_sport)
      return {} unless @class_size

      size = self.class.class_sizes(coach_sport).find { _1.to_s == @class_size } || refuse("book_class_size")
      GroupClasses::UsualRates.for(coach_sport).up_to(size).to_h
    end

    # The place picked from the suggestions, with the coach's distance charge for it; nil for a
    # place that is typed (only while place search isn't working) or left to be agreed.
    def pick!
      refuse("text_too_long") if @location_detail && @location_detail.length > DETAIL_MAX
      unless @place_ticket
        refuse("place_pick") if @location_name && Places.working?
        return nil
      end

      pick = Places::Chosen.read(@coach, @place_ticket, now: @now, session: @place_session)
      # The page showed a smaller charge than the coach's is now: they see the new one before asking.
      raise Refused.new("book_charge_changed", Copy.book_charge_changed(@coach, pick.quote)) if pick.quote.cents > @shown_charge_cents

      @location_name = pick.name
      pick
    end

    # What a lesson or series keeps about its place: the words, the saved place, the "Court or
    # meeting point" line (only with a place) and the distance charge.
    def place_columns
      { location_name: @location_name, place: @pick&.place, location_detail: (@location_detail if @location_name),
        **(@pick&.quote || Surcharges.none(:no_place)).columns }
    end

    # [[starts_at, ends_at]] for each lesson asked for: the times, with those next to each other on
    # the same day joined into one, earliest first. Every one must be free as a whole, and still as
    # long as the page showed it.
    def runs!
      refuse("book_times") if @times.empty? || @times.size > MAX_TIMES || @times.any?(&:nil?)

      times = @times.map { |from, to| [ from.in_time_zone, (to || from + 1.hour).in_time_zone ] }.uniq.sort
      runs = times.slice_when { |(from, to), (next_from, _)| next_from != to || next_from.to_date != from.to_date }.map { [ _1.first.first, _1.last.last ] }
      refuse("book_too_long") if runs.any? { |from, to| to - from > MAX_HOURS.hours }
      refuse("slot_not_offered") unless times.all? { |from, to| offered?(from, to) } && runs.all? { |from, to| free?(from, to) }
      runs
    end

    # Whether the page offers exactly this time now.
    def offered?(starts_at, ends_at)
      date = starts_at.to_date
      return false unless (@now.in_time_zone.to_date..self.class.last_date(@now)).cover?(date)

      @open_hours ||= Hash.new { |hours, on| hours[on] = self.class.open_hours(@coach, on, now: @now, diary: diary) }
      @open_hours[date].include?([ starts_at, ends_at ])
    end

    def free?(starts_at, ends_at)
      Coach::FreeSlots.new(@coach, date: starts_at.to_date, length_minutes: 60, now: @now, diary: diary).free?(starts_at, ends_at)
    end

    def diary
      @diary ||= Coach::FreeSlots::Diary.new(@coach, from: @now.in_time_zone.to_date, to: self.class.last_date(@now))
    end

    # The person themself (their learner is made the first time they book), one of their children,
    # or a child named on the form.
    def learner!
      return Learner.find_by(user: @user) || Learner.create!(user: @user, name: @user.name) unless @learner_id
      return Children.find_or_add(@user, name: @child_name, birth_year: @child_birth_year, now: @now) if @learner_id == NEW_CHILD

      Children.of(@user).find { _1.id == @learner_id } || refuse("book_who")
    end

    # Whether a request of this login already waits for a time that overlaps this one with the coach.
    def asked_already?(starts_at, ends_at)
      return true if Lesson.where(coach_profile: @coach, payer: @user, status: "waiting_for_coach")
                           .where("starts_at < ? AND ends_at > ?", ends_at, starts_at).exists?

      minute = minute_of_day(starts_at)
      RecurringSeries.where(coach_profile: @coach, payer: @user, status: "waiting_for_coach", weekday: starts_at.to_date.cwday)
                     .any? { _1.start_minute < minute + ((ends_at - starts_at) / 60) && _1.start_minute + _1.duration_minutes > minute }
    end

    def minute_of_day(time) = time.hour * 60 + time.min

    def make_lesson(coach_sport, learner, starts_at, ends_at)
      Lesson.create!(coach_profile: @coach, sport: coach_sport.sport, learner: learner, payer: @user,
                     starts_at: starts_at, ends_at: ends_at, court_booker: @court_booker,
                     student_note_for_coach: @note, status: "waiting_for_coach", created_via: "student_booking", class_rates: @class_rates,
                     rate_cents: coach_sport.hourly_rate_cents, created_at: @now, **@coach.booked_settings, **place_columns)
    end

    def make_series(coach_sport, learner, starts_at, ends_at)
      RecurringSeries.create!(coach_profile: @coach, sport: coach_sport.sport, learner: learner, payer: @user,
                              weekday: starts_at.to_date.cwday, start_minute: minute_of_day(starts_at),
                              duration_minutes: ((ends_at - starts_at) / 60).round, starts_on: starts_at.to_date,
                              court_booker: @court_booker, student_note_for_coach: @note,
                              status: "waiting_for_coach", class_rates: @class_rates, rate_cents: coach_sport.hourly_rate_cents, created_at: @now,
                              **@coach.booked_settings, **place_columns)
    end

    def tell_coach(record)
      if record.is_a?(Lesson)
        Notify.record(user: @coach.user, kind: "booking_requested", lesson: record,
                      data: { starts_at: record.starts_at.in_time_zone.iso8601, ends_at: record.ends_at.in_time_zone.iso8601,
                              learner_name: record.learner.name })
      else
        first = record.first_starts_at
        Notify.record(user: @coach.user, kind: "series_requested", series: record,
                      data: { starts_at: first.iso8601, ends_at: (first + record.duration_minutes.minutes).iso8601,
                              learner_name: record.learner.name })
      end
    end

    def refuse(code, message_key = code)
      raise Refused.new(code, Copy.refusal(message_key))
    end
  end
end
