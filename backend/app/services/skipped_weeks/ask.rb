module SkippedWeeks
  # The student, or a parent, asks for another time for a skipped week (spec, "Picking another time
  # for a skipped week", Joshua, 9 Dec 2026): the coach accepts first. It is a booking that waits for
  # the coach (waiting_for_coach, created_via skipped_week), at the weekly lesson's rate, length,
  # place and settings, naming the week it makes up; it offers one or more of the coach's free times
  # (BookingTime for each when several), and the coach accepts one (Requests::AcceptBooking) or
  # declines. It is held on the card, lapses, is taken back and declined as any booking is. The coach
  # is told (booking_requested, with skipped_date), and so is the parent who pays when the other
  # parent asked (Family, asked_for_another_time). A coach who takes no requests to move a lesson
  # still takes these (Joshua, 9 Dec 2026); the times offered follow the coach's limit for a move.
  #
  # A time is one the page offers: a free time of the coach's as long as the weekly lesson, leaving
  # the coach's travel time around other lessons, from the coach's minimum notice to 4 weeks ahead (Requests::Book's dates).
  #
  # Refused (Requests::Refused): week_not_open (the week can't have another time picked any more:
  # not skipped, the weekly lesson ended, more than 4 weeks after it, or another time already waits
  # or is booked), book_times (no time, more than 12, or one that can't be read), too_many_times,
  # slot_not_offered (a time twice, or one that isn't free), text_too_long (a note over 300
  # characters), payment_owed, card_needed, card_declined, card_still_checked, card_hold_unavailable, book_price_changed (the page said the
  # card pays something else: spec, "Charging and credits", 13).
  class Ask
    NOTE_MAX = ::Requests::Book::NOTE_MAX
    MAX_TIMES = ::Requests::Book::MAX_TIMES

    # lesson: the booking made. approve: the lesson, when the person's bank wants to approve its hold
    # with them (Payments::Approval); else nil.
    Result = Data.define(:lesson, :approve)

    # The most times one request can offer: the coach's limit for a request to move a lesson, when
    # the coach set one; else MAX_TIMES (also for a coach who takes no requests to move a lesson).
    def self.limit(coach_profile)
      limit = coach_profile.reschedule_times_limit
      limit&.positive? ? limit : MAX_TIMES
    end

    # The earliest start and the last date the page offers.
    def self.earliest(coach_profile, now) = ::Requests::Book.earliest(coach_profile, now)
    def self.last_date(now) = ::Requests::Book.last_date(now)

    # What a first press made, for a second one of the same form: the request that still waits for the coach, for the
    # same week and the same times, asked for by the same login. nil for anything else. id: the week's (Week#id).
    # Refuses when the first's card stopped it meanwhile (Requests::BookingHolds.wait_for).
    def self.made_before(user, id, times:)
      week = SeriesWeek.find_by(id: id.to_s, recurring_series_id: Family.series(user).select(:id))
      return if week.nil? || times.include?(nil)

      lesson = Lesson.find_by(status: "waiting_for_coach", make_up_series_id: week.recurring_series_id, make_up_usual_starts_at: week.usual_starts_at)
      return unless lesson && lesson.times.map(&:starts_at).sort == times.sort && lesson.events.exists?(kind: "made", user: user)

      ::Requests::BookingHolds.wait_for([ lesson ])
      Result.new(lesson: lesson, approve: (lesson if lesson.card_payments.exists?(status: "needs_action")))
    end

    # week: a SkippedWeeks::Week the user may pick for (SkippedWeeks.find). times: the starts offered
    # (nil for any that couldn't be read). shown_cents: what the page said it costs, as it was sent; nil from an app
    # build that doesn't send it, and then nothing is compared.
    def initialize(user, week, times:, now:, note: nil, shown_cents: nil)
      @user = user
      @week = week
      @series = week.series
      @coach = @series.coach_profile
      @times = Array(times)
      @note = note.to_s.strip.presence
      @now = now
      @shown = shown_cents.to_s.strip.presence
    end

    # What the page says it costs, in cents, and sends back: what the card pays for the one lesson asked for, held now
    # or later, after credit and the promo code and with the distance charge. It goes by the earliest time offered, as
    # the lesson's rate does. For the other parent, who doesn't pay, it is the price their page has without any credit:
    # what credit the one who pays has isn't theirs to know.
    def shown_cents
      pays? ? payment.card_cents : payment.card_lesson_cents + payment.surcharge_cents
    end

    # How the lesson asked for would be paid (Lessons::Payment), with the credit it would reserve (Credits::Settle).
    # Nothing is saved.
    def payment
      lesson = Lesson.new(lesson_columns)
      if pays?
        credit = Credits.balance(payer_id: lesson.payer_id, coach_profile_id: @coach.id, sport_id: lesson.sport_id, now: @now)
        lesson.reserved_credit_minutes = [ Credits::Settle.wanted_minutes(lesson), credit.minutes ].min
      end
      Lessons::Payment.new(lesson, now: @now)
    end

    # What the card pays for packages that renew because this uses up their credit, as Requests::Book#renewals; nil when
    # it uses none. For the one who pays only: the other parent isn't told of it.
    def renewals
      return unless pays? && payment.credit_minutes.positive?

      batches = Credits.open_batches(payer_id: @user.id, coach_profile_id: @coach.id, sport_id: @series.sport_id, now: @now)
      Packages::Renewals.new(batches, Credits::Settle.wanted_minutes(Lesson.new(lesson_columns)), now: @now)
    end

    # Whether the one asking is the one who pays.
    def pays? = @series.payer_id == @user.id

    def call
      refuse("book_times", Copy.refusal("book_times_most")) if @times.size > MAX_TIMES
      refuse("book_times") if @times.empty? || @times.any?(&:nil?)
      limit = self.class.limit(@coach)
      refuse("too_many_times", Copy.too_many_times(limit)) if @times.size > limit
      refuse("text_too_long") if @note && @note.length > NOTE_MAX
      BlockedWords.check!(@note, code: "text_too_long")
      Identity::Access.check_coach!(@coach)
      refuse("payment_owed", Copy.refusal("book_payment_owed")) if Payments.on? && UnpaidCharge.owing_by?(@series.payer)
      refuse_card if no_card? && !credit_covers?

      # Before the coach's lock, as a booking does (Requests::Book).
      GoogleCalendar::BusyNow.read(@coach.user, now: @now)
      ::Requests::BookingHolds.while_asking { |keep| ask(keep) }
    end

    private

    # Makes the lesson, holds its card and tells the coach. keep: Requests::BookingHolds.while_asking.
    def ask(keep)
      lesson = CoachLock.with(@coach) do
        record = @week.record.reload
        Family.member!(@user, @series)
        open = SkippedWeeks.week(record, @now)
        refuse("week_not_open") unless open && !SkippedWeeks.made_up?(@series, record.usual_starts_at)
        refuse("slot_not_offered") unless @times.uniq.size == @times.size && @times.all? { offered?(_1) }

        # As it is now, under the lock: what is compared is what the lesson keeps.
        @series = open.series
        compare = Payments.on? && @shown
        refuse("book_price_changed") if compare && @shown != shown_cents.to_s
        credit = payment.credit_minutes if compare && pays?
        # Asked again under the lock: another lesson can have the credit by now.
        refuse_card if no_card? && !credit_covers?
        made = make_lesson
        # The credit's last day can end after the request began, as in Requests::Book.
        refuse_card if no_card? && Lessons::Payment.new(made, now: @now).card_cents.positive?
        # The credit the page counted ended, or went to another lesson, before this one was saved (as Requests::Book).
        refuse("book_price_changed") if credit && credit != made.reserved_credit_minutes
        keep.call([ made ])
        made
      end
      # Outside the coach's lock: Airwallex can take seconds.
      approve = ::Requests::BookingHolds.place!([ lesson ], coach: @coach, now: @now)
      tell(lesson)
      Result.new(lesson: lesson, approve: approve)
    end

    def no_card? = Payments.on? && @series.payer.usable_card(@now.in_time_zone.to_date).nil?

    # Credit pays for all of it, so no card is needed (Joshua, M159), as for a booking (Requests::Book#credit_covers?):
    # not with a distance charge or a promo code. Only for the one who pays: a yes would tell the other parent that there
    # is credit.
    def credit_covers?
      pays? && payment.then { _1.promo_code.nil? && _1.credit_minutes.positive? && _1.card_cents.zero? }
    end

    def refuse_card = refuse("card_needed", Copy.refusal("book_card_needed"))

    def length = @series.duration_minutes.minutes

    # A free time of the coach's as long as the weekly lesson, between the minimum notice and the
    # last date offered.
    def offered?(starts_at)
      starts_at = starts_at.in_time_zone
      return false unless starts_at >= self.class.earliest(@coach, @now) && starts_at.to_date <= self.class.last_date(@now)

      @diary ||= Coach::FreeSlots::Diary.new(@coach, from: @now.in_time_zone.to_date, to: self.class.last_date(@now))
      slots = Coach::FreeSlots.new(@coach, date: starts_at.to_date, length_minutes: @series.duration_minutes, now: @now, diary: @diary,
                                          travel_minutes: @coach.travel_minutes, step_minutes: Coach::FreeSlots::STUDENT_STEP)
                              .call[:slots]
      slots.any? { _1[:state] == "free" && Time.iso8601(_1[:starts_at]) == starts_at }
    end

    def make_lesson
      lesson = Lesson.create!(lesson_columns)
      times = sorted_times
      times.each { lesson.booking_times.create!(starts_at: _1, ends_at: _1 + length) } if times.size > 1
      lesson
    end

    def sorted_times = @times.map(&:in_time_zone).sort

    # At the earliest time offered; it moves to the one the coach accepts.
    def lesson_columns
      starts_at = sorted_times.first
      {
        coach_profile: @coach, sport_id: @series.sport_id, learner_id: @series.learner_id, payer_id: @series.payer_id,
        starts_at: starts_at, ends_at: starts_at + length, status: "waiting_for_coach", created_via: "skipped_week",
        make_up_series: @series, make_up_usual_starts_at: @week.usual_starts_at,
        location_name: @series.location_name, place_id: @series.place_id, location_detail: @series.location_detail,
        court_booker: @series.court_booker, title: @series.title, student_note_for_coach: @note,
        rate_cents: @series.rate_for(starts_at), promo_code: @series.promo_code_for(@week.usual_starts_at),
        promo_most_cents: @series.promo_most_cents,
        cancellation_window_hours: @series.cancellation_window_hours, cancellation_night_before_minute: @series.cancellation_night_before_minute,
        weather_step_minutes: @series.weather_step_minutes,
        surcharge_cents: @series.surcharge_cents, surcharge_km: @series.surcharge_km,
        surcharge_tiers: @series.surcharge_tiers, surcharge_when_no_trip: @series.surcharge_when_no_trip,
        created_at: @now, asked_by: @user
      }
    end

    def tell(lesson)
      skipped_date = @week.starts_at.in_time_zone.to_date.iso8601
      data = { starts_at: iso(lesson.starts_at), ends_at: iso(lesson.ends_at), learner_name: lesson.learner.name,
               skipped_date: skipped_date }
      data[:times] = lesson.times.map { { starts_at: iso(_1.starts_at), ends_at: iso(_1.ends_at) } } if lesson.several_times?
      Notify.record(user: @coach.user, kind: "booking_requested", lesson: lesson, data: data)
      Family.tell_payer(lesson, by: @user, change: "asked_for_another_time", data: { skipped_date: skipped_date })
    end

    def iso(time) = time.in_time_zone.iso8601

    def refuse(code, message = Copy.refusal(code))
      raise ::Requests::Refused.new(code, message)
    end
  end
end
