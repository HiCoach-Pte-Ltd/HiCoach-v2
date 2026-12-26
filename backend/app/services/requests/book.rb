module Requests
  # A student, or a parent, asks for lessons from the coach's booking page (spec, "Booking a
  # lesson", "Student side, 8 Dec 2026" and "The length of a booked lesson, 11 Dec 2026"). They pick
  # the length (LENGTHS; 1 h when none is sent) and then one or more starts the page offers
  # (Book.starts): each becomes its own lesson of that length, even when one starts as another ends,
  # and two never overlap. Or they set a custom time (CustomTime; spec, "A custom time, 11 Dec 2026"),
  # which is one lesson, may be outside the weekly hours, and is never weekly.
  # Each lesson asked for waits for the coach (waiting_for_coach, created_via student_booking), who
  # accepts or declines each on its own (AcceptBooking, DeclineBooking). With "Repeat every week"
  # each becomes a weekly series request instead (AcceptSeries), which has no lesson until the
  # coach accepts; starts at the same time of the week are one request (once_a_week). A request doesn't hold its time: others can ask for it until the coach accepts
  # one. The coach is told once for each (booking_requested, series_requested).
  #
  # The rate is the coach's hourly rate for the sport, and the coach's settings are kept as they
  # are now (cancellation window, weather step), like any booking. While payments are on the
  # person needs a saved card unless credit pays for all of it (card_needed?), and can't book while a
  # lesson of theirs is still unpaid.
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
  # The page and the app send back what they said the card pays (shown_cents, from the method of that name). When
  # that has changed since, because the coach's rate changed or credit was used or ran out, nothing is made or held
  # (book_price_changed) and the page shows it as it is now. The same goes for the coach's rules that the page said and
  # the lesson then keeps (shown; shown_changed): until when cancelling is free, and what counts when weather stops it.
  # And for a distance charge they said isn't charged when no trip is made (place_shown; book_charge_changed).
  #
  # A promo code (promo_code; spec, "Promo codes", the rules of 21 Dec 2026): one of the coach's own, typed on
  # the page. A login uses a code once, so it comes off one lesson: the earliest lesson asked for that a card
  # pays anything for (rule 3), or the first weekly lesson asked for, whose lessons then take it for as long
  # as the code says (rule 4). The use is counted here, as the request is sent (rule 14). Never on a group
  # class (rule 5). One of HiCoach's own codes is taken as a coach's is: HiCoach pays its part (HicoachPays).
  #
  # Refused (Requests::Refused): promo_code (the code can't be used: the message says why), promo_class,
  # promo_no_card (credit pays for every lesson asked for), book_class_size (a size the coach has no rate for in the sport),
  # book_class_place, book_own_page, book_closed (the coach has no rate or no weekly
  # hours yet), book_sport, text_too_long, book_court, book_who, not_parent (a child on their list whom another
  # parent removed them from), payment_owed, card_needed,
  # book_times (none, more than 12, or one that can't be read), book_length (not one of LENGTHS),
  # book_overlap (two starts picked whose lessons overlap), slot_not_offered (a start the page
  # doesn't offer now: taken, too close to a lesson for the travel time, past the 4 weeks, or sooner
  # than the coach's minimum notice; for a custom time, any time that isn't CustomTime :free),
  # book_custom_off (the coach has custom times off), book_custom_time (a custom time that can't be
  # read, isn't in 15-minute steps of 30 minutes to 2 hours, or is sent with starts or weekly),
  # book_weekly_taken (repeat for a time another weekly lesson or class of the coach has in later weeks: weekly_taken),
  # book_asked_already (a request of theirs already waits for that time; with again, unless it is
  # this same request; or the child's other parent asked for it for the same child),
  # card_declined, card_still_checked (a second press whose wait for the first's card was stopped: BookingHolds.wait_for),
  # card_hold_unavailable (Airwallex couldn't be reached; nothing is booked),
  # place_pick, detail_needs_place, place_not_found, places_unavailable, link_distance_unmeasured, book_charge_changed,
  # book_price_changed, shown_changed.
  class Book
    HORIZON_DAYS = 28
    # The lengths a student picks from, in minutes (Joshua, 11 Dec 2026); the page opens on 1 h.
    LENGTHS = [ 30, 60, 90, 120 ].freeze
    DEFAULT_LENGTH = 60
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

    # Of starts picked at the same time of the week (two Wednesdays, 7:00 am), the earliest: a weekly lesson from it
    # is on the later dates too, and the coach could accept only one of two. runs: [[starts_at, anything]], earliest first.
    def self.once_a_week(runs) = runs.uniq { |starts_at, _| starts_at.in_time_zone.strftime("%u %H:%M") }

    # What a list of coaches loads first, so that open? and coach_sports read nothing more for each coach.
    PRELOAD = [ :weekly_availabilities, { coach_sports: :sport } ].freeze

    # The coach's sports that have a rate, by name.
    def self.coach_sports(coach_profile)
      listed = coach_profile.coach_sports
      (listed.loaded? ? listed : listed.includes(:sport)).select(&:hourly_rate_cents).sort_by { _1.sport.name }
    end

    # Whether the coach takes bookings on the page: a sport with a rate, and weekly hours.
    def self.open?(coach_profile)
      coach_sports(coach_profile).any? && coach_profile.weekly_availabilities.any?
    end

    # The class sizes a student can ask for in one of the coach's sports: those with a usual rate.
    def self.class_sizes(coach_sport) = (GroupClasses::UsualRates.for(coach_sport)&.sizes || []) - [ 1 ]

    # The starts the page shows on the date for a lesson of that length, as [starts_at, ends_at,
    # free] (Coach::FreeSlots#starts_to_book, with the coach's travel time), not sooner than the
    # minimum notice. Only a free one can be asked for. diary: a Coach::FreeSlots::Diary covering the date.
    def self.starts(coach_profile, date, length:, now:, diary:)
      Coach::FreeSlots.new(coach_profile, date: date, length_minutes: length, now: now, diary: diary, travel_minutes: coach_profile.travel_minutes)
                      .starts_to_book.select { |starts_at, _, _| starts_at >= earliest(coach_profile, now) }
    end

    # What one lesson of that length costs in the sport, in cents: the hourly rate for its minutes
    # (S$120 for 1 h 30 min at S$80 an hour).
    def self.price_cents(coach_sport, length) = Lesson.price_cents_for(coach_sport.hourly_rate_cents, length)

    # What the page says of the coach's rules that a lesson keeps from its booking, to compare and never to show: free
    # cancelling (Student::CancelLine.before), and the weather rule, where the page says one (Weather.booking_line).
    def self.shown(coach_profile)
      minute = coach_profile.cancellation_night_before_minute
      [ minute ? "night#{minute}" : "hours#{coach_profile.cancellation_window_hours}",
        coach_profile.weather_step_minutes == WeatherReport::WHOLE_LESSON ? "whole" : "part" ].join("-")
    end

    # The same of the coach's distance charge for the place picked: whether it is charged when no trip is made.
    def self.place_shown(coach_profile) = coach_profile.surcharge_when_no_trip ? "kept" : "dropped"

    # What the form sends as learner_id for a child named on the form (child_name, child_birth_year).
    NEW_CHILD = "new".freeze

    # times: the starts picked, as Times (nil for any that couldn't be read). length: the minutes,
    # one of LENGTHS as a number or a string; blank for 1 h. learner_id: one of the login's children, blank for the person themself, or NEW_CHILD with the child's name and
    # birth year (Children.find_or_add: child_name, child_birth_year). place_ticket: the suggestion
    # picked for the place, with place_charge_cents, the distance charge the page showed for it;
    # location_detail: the optional "Court or meeting point" line. class_size: the most students, to start
    # a group class; blank for a lesson. custom: a custom time as the page sends it ({day:, starts:,
    # minutes:}, CustomTime.read), in place of times and length; nil for none. again: the same request can
    # arrive twice (a second press, a bad connection): when every lesson or weekly request it asks for
    # already waits for the coach exactly as asked, call answers with those and makes, holds and tells
    # nothing new. shown_cents: what the page said the card pays, as it was sent; nil from an app build that doesn't
    # send it, and while the page had no amount to show, and then nothing is compared. shown and place_shown: what it said
    # of the coach's rules and of the distance charge (Book.shown, Book.place_shown), compared in the same way.
    def initialize(user, coach_profile, times:, now:, length: nil, sport_id: nil, repeat: false, learner_id: nil,
                   child_name: nil, child_birth_year: nil, location_name: nil, court_booker: nil, title: nil, note: nil,
                   place_ticket: nil, place_charge_cents: nil, place_session: nil, location_detail: nil, class_size: nil,
                   custom: nil, again: false, promo_code: nil, shown_cents: nil, shown: nil, place_shown: nil)
      @user = user
      @coach = coach_profile
      # A suggested start is on its day too, so the page can send it twice.
      @times = Array(times).uniq
      @custom = custom
      @length = length.to_s.presence || DEFAULT_LENGTH.to_s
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
      @title = title.to_s.squish.presence
      @note = note.to_s.strip.presence
      @class_size = class_size.to_s.presence
      @again = again
      @promo = promo_code.to_s.strip.presence
      @shown = shown_cents.to_s.strip.presence
      @shown_rules = shown.presence
      @place_shown = place_shown
    end

    def call
      refuse("book_own_page") if @coach.user_id == @user.id
      refuse("book_closed") unless self.class.open?(@coach)
      coach_sport = coach_sport!
      refuse("text_too_long") if [ [ @location_name, PLACE_MAX ], [ @title, LessonLinks::Form::TITLE_MAX ], [ @note, NOTE_MAX ] ].any? { |text, max| text.to_s.length > max }
      [ @title, @note ].each { BlockedWords.check!(_1, code: "text_too_long") }
      refuse("book_court") unless @court_booker.nil? || COURT_BOOKERS.include?(@court_booker)
      refuse("account_stopped") if BookingStop.stopped?(@user)
      refuse("payment_owed", "book_payment_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
      @class_rates = class_rates!(coach_sport)
      refuse("promo_class") if @promo && @class_size
      # Before the coach's lock: reading the place can mean asking Google.
      @pick = pick!
      refuse("book_class_place") if @class_size && @location_name.nil?
      # So is reading the coach's Google Calendar again: a time they made busy a minute ago is refused.
      GoogleCalendar::BusyNow.read(@coach.user, now: @now)

      BookingHolds.while_asking { |keep| ask(coach_sport, keep) }
    end

    # Makes what is asked for and holds its cards, or answers with what an earlier press made. keep: BookingHolds.while_asking.
    private def ask(coach_sport, keep)
      waiting = nil
      made = CoachLock.with(@coach) do
        runs = runs!
        learner = learner!
        waiting = asked_before(coach_sport, learner, runs) if @again
        if waiting.nil?
          asked = Waiting.new(@coach, @user)
          refuse("book_asked_already") if runs.any? { asked.overlaps?(_1, _2) }
          other = Waiting.asked_by_other_parent(@coach, @user, learner, runs)
          raise Refused.new("book_asked_already", Copy.other_parent_asked(other.name, learner.name)) if other
        end
        next waiting if waiting
        taken = @repeat ? weekly_taken : nil
        raise Refused.new("book_weekly_taken", Copy.book_weekly_taken(taken.starts_at)) if taken

        # Read again under the lock, so the price kept on the lessons is the one compared below.
        coach_sport = coach_sport!
        @class_rates = class_rates!(coach_sport)
        code = promo_code!(coach_sport, runs)
        lesson_for_code(code, planned) if code && !@repeat
        price_changed = Payments.on? && @shown && @shown != shown_cents.to_s
        check_rules!(price_changed)
        # Last, so whoever is sent to add a card has a request that can go out once it is saved.
        refuse("card_needed", "book_card_needed") if card_needed?
        refuse("book_price_changed") if price_changed
        credit = planned.map(&:reserved_credit_minutes) if Payments.on? && @shown && !@repeat
        records = runs.map { |starts_at, ends_at| @repeat ? make_series(coach_sport, learner, starts_at, ends_at) : make_lesson(coach_sport, learner, starts_at, ends_at) }
        use_code!(code, records) if code
        check_credit_taken!(records) if no_card? && !@repeat
        # A lesson takes its credit as it is saved (Credits::Settle). By then the credit's last day can be over, or
        # another lesson have it: the card would pay what the page said credit pays.
        refuse("book_price_changed") if credit && credit != records.map(&:reserved_credit_minutes)
        keep.call(records) unless @repeat
        records
      end
      return made_already(waiting) if waiting

      # Outside the coach's lock: Airwallex can take seconds.
      approve = @repeat ? nil : hold(made)
      made.each { tell_coach(_1) }
      @repeat ? Result.new(lessons: [], series: made, approve: nil) : Result.new(lessons: made, series: [], approve: approve)
    end

    # Whether the request waits for a card to be saved: the person has none that can be charged, and credit doesn't pay
    # for all of it. A lesson link that credit covers needs none either (LessonLinks::Page.card_needed?). The credit is
    # kept for the lesson from the moment it is asked for (Credits::Settle), so it can't be used up or run out before
    # the coach answers. A distance charge, a class and a weekly request always need a card, also with credit.
    def card_needed? = no_card? && !credit_pays?

    # What the card pays for what is asked for, in cents: all the lessons together, held now or later, after credit
    # and the promo code and with the distance charge shown; for a weekly request weekly_lesson_cents, as each of its
    # lessons is paid on its own. The page sends it back with the request. nil while the request would be refused.
    def shown_cents
      return weekly_lesson_cents if @repeat

      planned.sum { Lessons::Payment.new(_1, now: @now).card_cents }
    rescue Refused
      nil
    end

    # What asking holds on the card at once, in cents, for the booking page's money line (spec,
    # "Simpler booking screens", 11 Dec 2026). The lessons this request would make, each with the
    # credit saving it would reserve (Credits::Settle: the payer's credit with the coach for the
    # sport, the earliest lesson first), summed over those whose hold is due now, as `call` holds
    # them (BookingHolds, Payments::PlaceHold.due?). 0 when nothing is held at booking: payments
    # off, a weekly request (its first lessons are held once the coach accepts), credit covers it,
    # or every lesson is more than 6 days away. nil while the request would be refused (no start
    # picked yet, a start no longer free). Nothing is saved and nobody is asked: the place's
    # distance charge is the one the page showed (place_charge_cents).
    def held_cents
      return 0 if @repeat || !Payments.on?

      planned.sum { Payments::PlaceHold.due?(_1, @now) ? Lessons::Payment.new(_1, now: @now).card_cents : 0 }
    rescue Refused
      nil
    end

    # Credit pays for every lesson asked for, and the card for none of it, for the money line. Not said of a
    # weekly request, whose later lessons the card may pay for, or beside a promo code: promo_line says it.
    def credit_pays?
      !@repeat && credit_covers?
    end

    # The same for the lessons a weekly request starts with; the card pays for a later one once the credit runs out.
    # Never while payments are off, when no card pays.
    def credit_pays_first? = Payments.on? && !class? && credit_covers?

    # credit_minutes: the credit the lessons asked for would use; card_cents: what the card pays for the rest of them.
    Split = Data.define(:credit_minutes, :card_cents)

    # For the money line, when credit pays for a part and the card for the rest; nil otherwise, also for a weekly
    # request (as credit_pays?) and with payments off, when no card pays. Beside a promo code also when the card pays
    # nothing: promo_line then says "S$0", never the credit.
    def split
      return if @repeat || !Payments.on?

      lessons = planned
      split = Split.new(credit_minutes: lessons.sum(&:reserved_credit_minutes), card_cents: lessons.sum { Lessons::Payment.new(_1, now: @now).card_cents })
      split if split.credit_minutes.positive? && (split.card_cents.positive? || @promo)
    rescue Refused
      nil
    end

    # What the card pays for packages that renew because this request uses up their credit (Packages::Renewals), or
    # nil. The credit a renewal brings goes to the request's other lessons too, so a small one can renew again. Not
    # said of a weekly request, as credit_pays?.
    def renewals
      return if @repeat || planned.sum(&:reserved_credit_minutes).zero?

      renewals_for(planned.sum { Credits::Settle.wanted_minutes(_1) })
    rescue Refused
      nil
    end

    # The minutes of the lessons asked for that the card pays, for the line about those packages.
    def card_minutes
      planned.sum { Lessons::Payment.new(_1, now: @now).card_minutes }
    rescue Refused
      0
    end

    # The same for a weekly request, whose weeks use up all the credit there is: the price of the first package that
    # then renews.
    def weekly_renewal_cents
      return if planned.sum(&:reserved_credit_minutes).zero?

      Packages::Renew.next_cents(credit_batches, now: @now)
    rescue Refused
      nil
    end

    # The lessons of a weekly request's first 4 weeks (Series::Extend::AHEAD_DAYS) take their credit as they are made,
    # all at once when the coach accepts just before the first, so a small package can renew more than once for them:
    # [ how many lessons, what the card pays (Packages::Renewals) ]. Only the weeks accepting would really make a lesson
    # for: not one in a holiday or already taken, nor any after a weekly class ends it, and none of a weekly time the
    # coach can't accept (AcceptSeries#first_weeks). They take it at once, whichever day the coach accepts, when even
    # the last of them would be made today; several weekly times are accepted one by one.
    def first_weeks_renewals
      lessons = self.class.once_a_week(planned.map { [ _1.starts_at, _1 ] }).map(&:last)
      weeks = apart_each_week(first_weeks(lessons))
      minutes = weeks.sum { |lesson, made| Credits::Settle.wanted_minutes(lesson) * made.size }
      last_first = weeks.map { |lesson, _| lesson.starts_at.in_time_zone.to_date }.max
      made_today = (@now.in_time_zone.to_date + Series::Extend::AHEAD_DAYS).in_time_zone
      at_once = lessons.one? && weeks.flat_map(&:last).all? { _1.starts_at < made_today }
      [ weeks.sum { |_, made| made.size }, renewals_for(minutes, taken_until: last_first, at_once: at_once) ]
    rescue Refused
      [ 0, renewals_for(0) ]
    end

    # The first lesson asked for that the coach couldn't accept as a weekly one, or nil. The week one of the coach's
    # weekly lessons left free, cancelled, moved or skipped, is offered like any other start, and can only be booked
    # once (AcceptSeries: held_by_series, held_by_class). nil while the request would be refused, which has its own words.
    def weekly_taken
      lessons = self.class.once_a_week(planned.map { [ _1.starts_at, _1 ] }).map(&:last)
      (lessons - first_weeks(lessons).map(&:first)).first
    rescue Refused
      nil
    end

    # How many of the lessons asked for (a weekly lesson: its first ones) are already past their free cancelling, so
    # they are paid for once the coach accepts, for the money line. 0 when none of those would cost anything, and
    # while the request would be refused.
    def late_to_cancel
      Student::CancelLine.late(planned, now: @now)
    rescue Refused
      0
    end

    # What the card pays for each lesson of a weekly request that no credit or promo code covers, the distance charge
    # shown counted in, as every charge has it. nil while the request would be refused.
    def weekly_lesson_cents
      lesson = planned.first
      lesson.assign_attributes(reserved_credit_minutes: 0, promo_code: nil)
      Lessons::Payment.new(lesson, now: @now).card_cents
    rescue Refused
      nil
    end

    # Why the card pays more than a lesson asked for costs (spec, "Telling people about the minimum charge");
    # nil when it doesn't, or when promo_line says it.
    def least_line
      return unless Payments.on?

      raised = planned.map { Lessons::Payment.new(_1, now: @now) }.find { _1.raised? && (@repeat || _1.promo_off_cents.zero?) } or return
      Copy.least_line(raised)
    rescue Refused
      nil
    end

    def weekly? = @repeat
    def class? = !@class_size.nil?

    # What the promo code typed would do, for the booking page, before anything is sent: a sentence with the
    # price after it, "S$40 (S$40 off with SUMMER10)", or why it can't be used. nil with no code typed, or
    # while the request itself would be refused (no start picked yet). Nothing is saved or counted.
    def promo_line = promo_said&.line

    # That sentence, and whether it says why the code can't be used.
    PromoSaid = Data.define(:line, :refused) do
      def refusal = (line if refused)
    end

    def promo_said
      return unless @promo

      PromoSaid.new(line: promo_takes_off, refused: false)
    rescue PromoCodes::Refused => e
      PromoSaid.new(line: e.message, refused: true)
    rescue Refused => e
      PromoSaid.new(line: e.message, refused: true) if e.code.start_with?("promo_")
    end

    def promo_takes_off
      coach_sport = coach_sport!
      refuse("promo_class") if @class_size.present?

      runs = runs!
      code = promo_code!(coach_sport, runs)
      return weekly_promo(code, coach_sport, runs) if @repeat

      on = takes_code(planned) || refuse("promo_no_card")
      PromoCodes::Find.check_time!(code, on.starts_at)
      Copy.promo_lesson(Lessons::Payment.new(on, now: @now), first_of_several: runs.size > 1)
    end
    private :promo_takes_off

    # What the code would do if the lessons asked for were weekly, for the question asked before sending; nil with no
    # code, or one that can't be used so.
    def promo_line_if_weekly
      return if @promo.nil? || @class_size.present?

      coach_sport = coach_sport!
      runs = runs!
      weekly_promo(promo_code!(coach_sport, runs, time: true), coach_sport, runs)
    rescue Refused
      nil
    end

    # What this request asks for, for the app's details step: the coach's sport and [[starts_at,
    # ends_at]] of each lesson, earliest first; nil while it would be refused. Nothing is saved.
    Asked = Data.define(:coach_sport, :runs)

    def asked
      Asked.new(coach_sport: coach_sport!, runs: runs!)
    rescue Refused
      nil
    end

    # Who it is for, when they are on record already.
    def known_learner
      @learner_id ? Children.acting_for(@user).find { _1.id == @learner_id } : Learner.find_by(user: @user)
    end

    # For whoever is signed in, who has no learner until they first book.
    def for_self? = @learner_id.nil?

    private

    def no_card? = Payments.on? && @user.usable_card(Credits.today(@now)).nil?

    # The lesson keeps the coach's rules as they are in @coach, so those are the ones compared with what the page said.
    def check_rules!(price_changed)
      if @place_shown == "dropped" && @pick&.quote&.charged? && @coach.surcharge_when_no_trip
        raise Refused.new("book_charge_changed", Copy.book_charge_no_trip(@coach))
      end
      return unless @shown_rules

      now = self.class.shown(@coach)
      cancelling, weather = @shown_rules.split("-").zip(now.split("-")).map { |said, is| said != is }
      Shown.check!(@shown_rules, now, Copy.shown_changed([ ("the price" if price_changed), ("how long you can cancel for free" if cancelling),
                                                           ("what counts when weather stops a lesson" if weather) ], "booked"))
    end

    # A lesson takes its credit by the time it is saved (Lesson#settle_credit), and the credit's last day can end after
    # the request began: then a card is needed after all, and what is said from here on goes by the new day.
    def check_credit_taken!(lessons)
      return if lessons.all? { Lessons::Payment.new(_1, now: @now).card_cents.zero? }

      @now = Time.current
      refuse("card_needed", "book_card_needed")
    end

    def credit_covers?
      return false if @promo

      planned.all? { _1.reserved_credit_minutes.positive? && Lessons::Payment.new(_1, now: @now).card_cents.zero? }
    rescue Refused
      false
    end

    # Each lesson asked for, with the weeks a weekly request from it makes first once the coach accepts it; without
    # those the coach can't accept, because something else weekly has the time.
    def first_weeks(lessons)
      columns = [ coach_sport!, known_learner ]
      weekly = { holds: Series::Holds.checker(@coach), classes: GroupClasses::WeeklyHolds.checker(@coach) }
      lessons.filter_map do |lesson|
        series = RecurringSeries.new(series_columns(*columns, lesson.starts_at, lesson.ends_at))
        [ lesson, AcceptSeries.new(@coach, series, now: lesson.starts_at).first_weeks(**weekly) ]
      rescue Refused
        nil
      end
    end

    # Without those that have an earlier one's weekly time (Sunday 9:00 am twice): the coach can accept only one of them.
    def apart_each_week(weeks)
      weeks.each_with_object([]) do |(lesson, made), kept|
        length = lesson.duration_minutes.minutes
        kept << [ lesson, made ] if kept.all? { |other, _| ((lesson.starts_at - other.starts_at) % 1.week).between?(length, 1.week - length) }
      end
    end

    def renewals_for(minutes, **taken) = Packages::Renewals.new(credit_batches, minutes, now: @now, **taken)

    # The credit the request would take, in the order it is taken.
    def credit_batches
      Credits.open_batches(payer_id: @user.id, coach_profile_id: @coach.id, sport_id: coach_sport!.sport_id, now: @now)
    end

    # The lessons this request would make, unsaved, each with the credit it would reserve (Credits::Settle:
    # the payer's credit with the coach for the sport, the earliest lesson first) and the promo code on the
    # one that would take it. The place's distance charge is the one the page showed. A code that can't be
    # used is left off: promo_line says why.
    def planned
      coach_sport = coach_sport!
      @class_rates = class_rates!(coach_sport)
      credit = Credits.balance(payer_id: @user.id, coach_profile_id: @coach.id, sport_id: coach_sport.sport_id, now: @now).minutes
      lessons = runs!.map do |starts_at, ends_at|
        lesson = Lesson.new(**lesson_columns(coach_sport, nil, starts_at, ends_at), surcharge_cents: (@place_ticket ? [ @shown_charge_cents, 0 ].max : 0))
        lesson.reserved_credit_minutes = [ Credits::Settle.wanted_minutes(lesson), credit ].min
        credit -= lesson.reserved_credit_minutes
        lesson
      end
      code = begin
        promo_code!(coach_sport, lessons.map { [ _1.starts_at, _1.ends_at ] }) unless @class_size
      rescue Refused
        nil
      end
      on = takes_code(lessons) if code
      on.promo_code = code if on && (@repeat || PromoCodes::Find.lesson_time?(code, on.starts_at))
      lessons
    end

    # The typed code, if this login can use it with the coach; nil with none typed. A weekly lesson is asked
    # about the first time asked for. One of HiCoach's codes can be for some lesson days and times only, and a
    # code comes off the earliest lesson a card pays for, so a request for lessons is asked about that lesson's
    # start once it is known (use_code!, planned, promo_line).
    def promo_code!(coach_sport, runs, time: @repeat)
      return unless @promo

      PromoCodes::Find.call(typed: @promo, coach: @coach, sport: coach_sport.sport, payer: @user, starts_at: runs.first.first,
                            time: time, now: @now)
    rescue PromoCodes::Refused => e
      raise Refused.new("promo_code", e.message)
    end

    # Credit pays before the card, so a week it pays for in full isn't at the code's price.
    def weekly_promo(code, coach_sport, runs)
      line = Copy.promo_weekly(code, self.class.price_cents(coach_sport, ((runs.first.last - runs.first.first) / 60).round))
      return line unless Payments.on? && planned.sum(&:reserved_credit_minutes).positive?

      "#{line} Your credit pays first, and #{code.code} only comes off what your card pays."
    end

    # Counts the use and puts the code on the record that takes it.
    def use_code!(code, records)
      on = @repeat ? records.first : lesson_for_code(code, records)
      PromoCodes::Uses.count!(code, payer: @user, on: on, now: @now)
    rescue PromoCodes::Refused => e
      raise Refused.new("promo_code", e.message)
    end

    # The one of these lessons the code comes off; refuses when credit pays for them all, or the code isn't for its time.
    def lesson_for_code(code, lessons)
      on = takes_code(lessons) || refuse("promo_no_card")
      PromoCodes::Find.check_time!(code, on.starts_at)
      on
    rescue PromoCodes::Refused => e
      raise Refused.new("promo_code", e.message)
    end

    # The lesson a code comes off: the earliest a card pays anything for.
    def takes_code(lessons) = lessons.find { Lessons::Payment.new(_1, now: @now).lesson_part_cents.positive? }

    # The login's requests still waiting that are this same request (the learner, sport, times, place and its
    # detail line, court, title, note, class and promo code), one for each lesson or weekly time asked for; nil
    # unless all are.
    def asked_before(coach_sport, learner, runs)
      same = { coach_profile: @coach, payer: @user, learner: learner, sport: coach_sport.sport, status: "waiting_for_coach",
               place: @pick&.place, location_name: @location_name, location_detail: (@location_detail if @location_name),
               court_booker: @court_booker, title: @title, student_note_for_coach: @note, class_rates: @class_rates }
      found = runs.map do |starts_at, ends_at|
        if @repeat
          RecurringSeries.find_by(**same, weekday: starts_at.to_date.cwday, start_minute: minute_of_day(starts_at),
                                          duration_minutes: ((ends_at - starts_at) / 60).round, starts_on: starts_at.to_date)
        else
          Lesson.find_by(**same, created_via: "student_booking", starts_at: starts_at, ends_at: ends_at)
        end
      end
      # A code typed since, or taken out, changes what is paid: that isn't what was asked for.
      found if found.all? && found.filter_map { _1.promo_code&.code } == [ (PromoCodes.word(@promo) if @promo) ].compact
    end

    # The same request sent again: what the first made, with the lesson whose hold the bank still
    # wants to approve. Refuses when the first's card stopped it meanwhile (BookingHolds.wait_for).
    def made_already(records)
      return Result.new(lessons: [], series: records, approve: nil) if @repeat

      BookingHolds.wait_for(records)
      Result.new(lessons: records, series: [], approve: records.find { _1.card_payments.exists?(status: "needs_action") })
    end

    # The coach's sport asked for: the only one when none is sent.
    def coach_sport!
      list = self.class.coach_sports(@coach)
      (list.one? && @sport_id.blank? ? list.first : list.find { _1.sport_id == @sport_id.to_s }) || refuse("book_sport")
    end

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
      refuse("detail_needs_place") if @location_detail && @location_name.nil? && @place_ticket.nil?
      unless @place_ticket
        refuse("place_pick") if @location_name && Places.working?
        return nil
      end

      pick = Places::Chosen.read(@coach, @place_ticket, by: @user, now: @now, session: @place_session)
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

    # [[starts_at, ends_at]] for each lesson asked for, earliest first: a lesson of the length from
    # each start picked. The same start twice is one lesson; two that overlap are refused, and every
    # one must be a free start the page offers now.
    def runs!
      return custom_run! if @custom

      length = LENGTHS.find { _1.to_s == @length } || refuse("book_length")
      refuse("book_times", "book_times_most") if @times.size > MAX_TIMES
      refuse("book_times") if @times.empty? || @times.any?(&:nil?)

      runs = @times.map(&:in_time_zone).uniq.sort.map { [ _1, _1 + length.minutes ] }
      refuse("book_overlap") if runs.each_cons(2).any? { |(_, ends_at), (next_at, _)| next_at < ends_at }
      refuse("slot_not_offered") unless runs.all? { |starts_at, _| offered?(starts_at, length) }
      @repeat ? self.class.once_a_week(runs) : runs
    end

    # [[starts_at, ends_at]] of the one lesson a custom time asks for, while the coach takes custom
    # times and nothing of theirs takes it now.
    def custom_run!
      refuse("book_custom_off") unless @coach.custom_times
      time = CustomTime.read(**@custom.slice(:day, :starts, :minutes)) || refuse("book_custom_time")
      refuse("book_custom_time") if @repeat || @times.any?
      refuse("slot_not_offered") unless time.check(@coach, now: @now) == :free

      [ [ time.starts_at, time.ends_at ] ]
    end

    # Whether the page offers this start, free, for a lesson of that length now.
    def offered?(starts_at, length)
      date = starts_at.to_date
      return false unless (@now.in_time_zone.to_date..self.class.last_date(@now)).cover?(date)

      @starts ||= Hash.new { |all, on| all[on] = self.class.starts(@coach, on, length: length, now: @now, diary: diary) }
      @starts[date].any? { |at, _, free| free && at == starts_at }
    end

    def diary
      @diary ||= Coach::FreeSlots::Diary.new(@coach, from: @now.in_time_zone.to_date, to: self.class.last_date(@now))
    end

    # The person themself (their learner is made the first time they book), one of their children,
    # or a child named on the form.
    def learner!
      return Learner.find_by(user: @user) || Learner.create!(user: @user, name: @user.name) unless @learner_id
      return Children.find_or_add(@user, name: @child_name, birth_year: @child_birth_year, now: @now) if @learner_id == NEW_CHILD

      child = Children.kept { Children.acting_for(@user).find { _1.id == @learner_id } }
      return child if child

      # On their list, because they paid, but another parent removed them: told so. Anyone else isn't told whose child it is.
      # Read anew: they may have taken the child off their list since the search above (Children.kept).
      Learner.uncached { Children.of(@user).find { _1.id == @learner_id }&.then { Children.parent!(@user, _1) } }
      refuse("book_who")
    end

    def minute_of_day(time) = time.hour * 60 + time.min

    def make_lesson(coach_sport, learner, starts_at, ends_at)
      Lesson.create!(**lesson_columns(coach_sport, learner, starts_at, ends_at), **place_columns)
    end

    # What a lesson asked for keeps, but its place: held_cents builds the same lesson.
    def lesson_columns(coach_sport, learner, starts_at, ends_at)
      { coach_profile: @coach, sport: coach_sport.sport, learner: learner, payer: @user,
        starts_at: starts_at, ends_at: ends_at, court_booker: @court_booker, title: @title,
        student_note_for_coach: @note, status: "waiting_for_coach", created_via: "student_booking", class_rates: @class_rates,
        rate_cents: coach_sport.hourly_rate_cents, created_at: @now, **@coach.booked_settings }
    end

    def make_series(coach_sport, learner, starts_at, ends_at)
      RecurringSeries.create!(**series_columns(coach_sport, learner, starts_at, ends_at), **place_columns)
    end

    # What a weekly request keeps, but its place: first_weeks builds the same series.
    def series_columns(coach_sport, learner, starts_at, ends_at)
      { coach_profile: @coach, sport: coach_sport.sport, learner: learner, payer: @user,
        weekday: starts_at.to_date.cwday, start_minute: minute_of_day(starts_at),
        duration_minutes: ((ends_at - starts_at) / 60).round, starts_on: starts_at.to_date,
        court_booker: @court_booker, title: @title, student_note_for_coach: @note,
        status: "waiting_for_coach", class_rates: @class_rates, rate_cents: coach_sport.hourly_rate_cents, created_at: @now,
        **@coach.booked_settings }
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
