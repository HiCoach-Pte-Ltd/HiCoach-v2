module Lessons
  # The coach books a lesson the student has already agreed to, as confirmed (spec, "Lessons the coach
  # confirms", Joshua, 11 Dec 2026). Nobody accepts it: it is confirmed at once, so it blocks its time,
  # goes into both Google Calendars (Lesson's WritesToCalendar) and reserves the student's credit
  # (Credits::Settle, as any booked lesson does); the credit is used at the lesson's end.
  #
  # - Credits only: the credit the one who pays has with this coach in the sport must cover the whole
  #   lesson. No card is held or charged, so a lesson with a distance charge, which the card always
  #   pays, can't be booked this way.
  # - It starts at least 24 hours later, and the student can cancel it free for 24 hours after being
  #   told (lessons.free_cancel_until; Lesson#cancellation_window_closes_at). After that the coach's
  #   usual cancellation rules apply.
  # - The one who pays is told at once (lesson_booked_by_coach), and every other request waiting for
  #   the time is declined (Requests::DeclineCompeting), as when the coach accepts a booking.
  # - The same lesson sent twice is booked once: the second answer is the lesson the first made.
  #
  # Refused (Requests::Refused) as New lesson's form refuses (LessonLinks::Form), when the time is
  # taken (Requests::TimeCheck), and with a confirm_* code when the lesson has to go out as a lesson
  # link instead (why_not).
  #
  # A weekly lesson too (spec, "Weekly lessons too"). The credit must cover its first lesson. It starts
  # as a weekly lesson the student accepted does (Requests::AcceptSeries): its weeks are made 4 ahead
  # and each reserves credit as far as the credit goes, the soonest first; credit that comes later (a
  # package that renews) goes to the weeks already made (Credits::TopUp). A week the credit doesn't
  # cover is paid by the saved card under the usual hold rules (CardHoldsJob, CardChargesJob), and
  # with no saved card it goes out as a lesson link, and the coach is told (Series::WeekAsLink).
  # recurring_series.coach_confirmed_at says the weekly lesson was booked this way.
  class BookConfirmed
    VIA = "coach_confirmed".freeze
    # The least notice, and how long the student can cancel free after being told.
    NOTICE = 24.hours
    FREE_FOR = 24.hours
    BUTTON = "Book as confirmed".freeze
    LINK = "Send it as a lesson link.".freeze

    # What the form says about one lesson for one of the coach's students.
    Asked = Data.define(:learner, :payer, :sport, :starts_at, :minutes, :repeats, :student_picks, :quote)

    def initialize(coach_profile, params, now:)
      @coach = coach_profile
      @params = params
      @now = now
    end

    # The lesson booked.
    def call
      CoachLock.with(@coach) do
        form = LessonLinks::Form.new(@coach, @params, now: @now)
        refuse("confirm_student", Copy.refusal("confirm_student")) if form.student.new?
        asked = Asked.new(learner: form.student.learner, payer: form.student.payer, sport: form.sport, starts_at: form.starts_at,
                          minutes: form.duration_minutes, repeats: form.repeats, student_picks: form.place_chosen_by == "student",
                          quote: Surcharges.quote(@coach, form.place))
        same = booked_already(asked)
        next same if same

        why = self.class.why_not(@coach, asked, now: @now)
        refuse(*why) if why
        form.repeats ? book_weekly(form, asked) : book(form, asked)
      end
    end

    # What New lesson shows about booking it as confirmed, with the time's check (LessonLinks::Check):
    # nil when there is nothing to say (no student of the coach's picked, an account switched off, a
    # time that can't be had, or a student with no credit in the sport). Otherwise { allowed: true,
    # button:, line:, question:, lines:, heading:, price_note: } with the words of the button, the sheet
    # that asks first, and the form's heading and price note, which then speak of both ways; or
    # { allowed: false, line:, price_note: } with why it goes out as a lesson link, and that the credit pays
    # for it then too (price_note left out for someone who can't be booked in right now).
    def self.offer(coach, params, now:)
      given = params[:student] || {}
      pair = coach.coach_students.includes(:learner, :payer).find_by(learner_id: given[:learner_id].to_s, payer_id: given[:payer_id].to_s)
      return if pair.nil? || [ pair.payer, pair.learner.user ].compact.any? { Identity::Access.refused?(_1) } ||
                Children.acting([ pair ]).empty?

      form = LessonLinks::Form.new(coach, params, now: now, time_only: true)
      student_picks = params[:place_chosen_by] == "student"
      place = Place.find_by(id: params[:place_id].to_s.presence) unless student_picks
      asked = Asked.new(learner: pair.learner, payer: pair.payer, sport: form.sport, starts_at: form.starts_at,
                        minutes: form.duration_minutes, repeats: form.repeats, student_picks: student_picks,
                        quote: Surcharges.quote(coach, place))
      balance = credit(coach, asked, now)
      return if balance.none?

      why = why_not(coach, asked, now: now)
      return { allowed: false, line: why.last, price_note: sent_note(asked, balance, why.first) }.compact if why

      offer = asked.repeats ? weekly_words(asked, balance) : words(asked)
      declines = Copy.declines(asking(coach, form, now), "lesson", "Booking it")
      offer.merge(lines: [ *offer[:lines], declines ].compact)
    end

    # Whose requests booking it would decline (call): a weekly lesson takes its time every week, up to
    # the coach's weekly class when it stops for one.
    def self.asking(coach, form, now)
      return Requests::DeclineCompeting.asking(coach, starts_at: form.starts_at, ends_at: form.ends_at) unless form.repeats

      local = form.starts_at.in_time_zone
      series = RecurringSeries.new(coach_profile: coach, weekday: local.to_date.cwday, start_minute: local.hour * 60 + local.min,
                                   duration_minutes: form.duration_minutes, starts_on: local.to_date,
                                   ends_on: LessonLinks::Check.new(form).ends_on)
      Requests::DeclineCompeting.asking_for_series(coach, series, now: now)
    end

    def self.words(asked)
      name = Copy.first_name(asked.payer.name)
      paid = "#{Copy.duration(asked.minutes)} of #{name}'s #{asked.sport.name.downcase} credit"
      { allowed: true, button: BUTTON,
        line: "Has #{name} already agreed to this lesson? Book it as confirmed and #{name} doesn't need to accept. It is paid with #{paid}.",
        question: "Book this lesson as confirmed?",
        heading: "Send a lesson or book it as confirmed",
        price_note: "If you send it, #{name} sees the price before accepting. If you book it as confirmed, it is paid with #{paid}.",
        lines: [ "Only do this if #{name} has agreed to it. #{name} isn't asked to accept.",
                 "It is paid with #{paid}. No card is charged for the lesson.",
                 "#{name} is told now and can cancel free for #{FREE_FOR.in_hours.to_i} hours. After that, your usual cancellation rules apply." ].map { Copy.sentences(_1) } }
    end

    # A weekly lesson: the credit pays while it lasts, then the saved card, or a lesson link each week.
    def self.weekly_words(asked, balance)
      name = Copy.first_name(asked.payer.name)
      paid = "#{name}'s #{asked.sport.name.downcase} credit, #{Copy.duration(balance.minutes)} now"
      { allowed: true, button: BUTTON,
        line: "Has #{name} already agreed to this weekly lesson? Book it as confirmed and #{name} doesn't need to accept. " \
              "The lessons are paid with #{paid}, then by #{name}'s saved card.",
        question: "Book this weekly lesson as confirmed?",
        heading: "Send a lesson or book it as confirmed",
        price_note: "If you send it, #{name} sees the price before accepting. If you book it as confirmed, the lessons are paid " \
                    "with #{paid}, then by #{name}'s saved card.",
        lines: [ "Only do this if #{name} has agreed to it. #{name} isn't asked to accept.",
                 "The lessons are paid with #{paid}. No card is charged while the credit lasts.",
                 "Once the credit runs out, each lesson is paid by #{name}'s saved card. If #{name} has no saved card, " \
                 "that lesson goes to #{name} as a lesson link to accept and pay, and you are told.",
                 "#{name} is told now and can cancel free for #{FREE_FOR.in_hours.to_i} hours. After that, your usual cancellation rules apply." ].map { Copy.sentences(_1) } }
    end

    # Under the price of a lesson that can only be sent: what credit pays for once it is accepted (Lessons::Payment:
    # credit first, then the card, which always pays a distance charge).
    def self.sent_note(asked, balance, code)
      return if code == "confirm_unavailable"

      name = Copy.first_name(asked.payer.name)
      credit = "#{name}'s #{asked.sport.name.downcase} credit"
      paid = if asked.repeats
        "The lessons are paid with #{credit}, #{Copy.duration(balance.minutes)} now, then by #{name}'s saved card." \
          "#{" The card pays each lesson's distance charge." if asked.quote.cents.positive?}"
      else
        minutes = [ balance.minutes, asked.minutes ].min
        by_card = if minutes < asked.minutes then ", then by card"
        elsif asked.quote.cents.positive? then ", and the distance charge by card"
        end
        "It is paid with #{Copy.duration(minutes)} of #{credit}#{by_card}."
      end
      "#{name} sees the price before accepting. #{paid}"
    end
    private_class_method :asking, :words, :weekly_words, :sent_note

    # Why the lesson can't be booked as confirmed, [code, sentence], or nil when it can. The time
    # itself is TimeCheck's. A weekly lesson is asked about its first lesson.
    def self.why_not(coach, asked, now:)
      name = Copy.first_name(asked.payer.name)
      day = asked.starts_at.in_time_zone.to_date
      if asked.student_picks then [ "confirm_place", Copy.refusal("confirm_place") ]
      elsif asked.quote.cents.positive? then [ "confirm_distance", Copy.refusal("confirm_distance") ]
      elsif asked.starts_at < now + NOTICE then [ "confirm_notice", Copy.refusal("confirm_notice") ]
      # One sentence for the three: the coach isn't told which, nor that the student is away.
      elsif StudentHolidays.away_ids([ asked.learner.id ], coach, day).any? || BookingStop.stopped?(asked.payer) ||
          (Payments.on? && UnpaidCharge.owing_by?(asked.payer))
        [ "confirm_unavailable", "This lesson can't be booked as confirmed for #{name} right now. #{LINK}" ]
      elsif (left = credit(coach, asked, now).minutes) < asked.minutes
        has = left.zero? ? "no #{asked.sport.name.downcase} credit with you" : "#{Copy.duration(left)} of #{asked.sport.name.downcase} credit left"
        [ "confirm_credit", "#{name.upcase_first} has #{has}, which doesn't cover #{asked.repeats ? 'the first lesson' : 'this lesson'}. #{LINK}" ]
      end
    end

    def self.credit(coach, asked, now)
      Credits.balance(payer_id: asked.payer.id, coach_profile_id: coach.id, sport_id: asked.sport.id, now: now)
    end
    private_class_method :credit

    # "Chloe's lesson on Fri 18 Dec, 9:00 am is booked. Lisa has been told and can cancel free until
    # Thu 17 Dec, 9:00 am.": the end of the 24 hours, or of the coach's own window when that is later.
    # A weekly lesson's first lesson: "Chloe's weekly lesson, Fridays at 9:00 am from Fri 18 Dec, is booked. ..."
    def self.booked_line(lesson)
      whose = Copy.first_name(lesson.learner.name).upcase_first
      series = lesson.recurring_series
      what = if series then "#{whose}'s weekly lesson, #{Prices::Lines.series_when(series)} from #{Copy.day(lesson.starts_at)}, is booked."
      else "#{whose}'s lesson on #{Copy.day_time(lesson.starts_at)} is booked."
      end
      "#{what} #{Copy.first_name(lesson.payer.name).upcase_first} has been told and can cancel free until #{Copy.day_time(lesson.cancellation_window_closes_at)}."
    end

    private

    # The lesson an earlier, identical request booked: for a weekly lesson, its first.
    def booked_already(asked)
      ends_at = asked.starts_at + asked.minutes.minutes
      same = { coach_profile: @coach, learner: asked.learner, payer: asked.payer, sport: asked.sport }
      return Lesson.find_by(**same, created_via: VIA, status: "confirmed", starts_at: asked.starts_at, ends_at: ends_at) unless asked.repeats

      local = asked.starts_at.in_time_zone
      series = RecurringSeries.where.not(coach_confirmed_at: nil)
                              .find_by(**same, status: "active", starts_on: local.to_date, start_minute: local.hour * 60 + local.min,
                                       duration_minutes: asked.minutes)
      series&.lessons&.find_by(status: "confirmed", starts_at: asked.starts_at, ends_at: ends_at)
    end

    def book(form, asked)
      Requests::TimeCheck.refuse_unless_free!(@coach, form.starts_at, form.ends_at)
      LessonLinks::Check.new(form, quote: asked.quote).refuse_other!(@params[:shown])
      lesson = Lesson.create!(**LessonLinks::Create.lesson_columns(@coach, form, asked.quote), learner: asked.learner, payer: asked.payer,
                              starts_at: form.starts_at, ends_at: form.ends_at, status: "confirmed", created_via: VIA,
                              free_cancel_until: @now + FREE_FOR)
      refuse_unless_reserved!(lesson)
      # A student already, or somebody who only bought a package until now (CoachStudent.bought).
      CoachStudent.join!(@coach, payer: asked.payer, learner: asked.learner, on: @now.in_time_zone.to_date)
      Requests::DeclineCompeting.call(@coach, starts_at: lesson.starts_at, ends_at: lesson.ends_at, except: lesson, now: @now)
      tell(lesson)
      OtherParents.tell_of("booked", lesson)
      lesson
    end

    # The weekly lesson's first lesson. The weekly time is checked as a weekly lesson link's is
    # (LessonLinks::Check), and the weekly lesson starts as one the student accepted does: its weeks
    # are made, the weeks that are taken skipped and every other request for its time declined
    # (Requests::AcceptSeries). The coach's notes go on every lesson made now, as on a link's.
    def book_weekly(form, asked)
      check = LessonLinks::Check.new(form, quote: asked.quote)
      refusal = check.refusal
      refuse(refusal[:code], refusal[:message]) if refusal
      check.refuse_other!(@params[:shown])

      series = RecurringSeries.create!(**LessonLinks::Create.series_columns(@coach, form, asked.quote), learner: asked.learner,
                                       payer: asked.payer, status: "waiting_for_student", coach_confirmed_at: @now)
      lessons = Requests::AcceptSeries.new(@coach, series, now: @now, from_link: true).call.lessons
      first = lessons.find { _1.starts_at == form.starts_at }
      refuse("time_taken", Copy.refusal("time_taken")) unless first
      refuse_unless_reserved!(first)
      Lesson.where(id: lessons).update_all(coach_note_for_student: form.note_for_student, coach_private_note: form.private_note)
      tell(first, series: series)
      first
    end

    # Credits only: whatever the balance said, the lesson (a weekly lesson's first) stands only with
    # all of it reserved.
    def refuse_unless_reserved!(lesson)
      return if Lesson.where(id: lesson.id).pick(:reserved_credit_minutes) == lesson.duration_minutes

      refuse("confirm_credit", "#{Copy.first_name(lesson.payer.name).upcase_first}'s credit doesn't cover this lesson. #{LINK}")
    end

    def tell(lesson, series: nil)
      Notify.record(user: lesson.payer, kind: "lesson_booked_by_coach", lesson: lesson, series: series,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            free_until: lesson.cancellation_window_closes_at.in_time_zone.iso8601 })
    end

    def refuse(code, message)
      raise Requests::Refused.new(code, message)
    end
  end
end
