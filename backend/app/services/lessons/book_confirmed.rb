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
  # shortcut: one lesson only. A weekly lesson is refused (confirm_weekly) and still goes out as a
  # lesson link; build it with its own rules (spec, "Weekly lessons too": weeks past the credit go to
  # the saved card, or out as lesson links) before offering it.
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
        Requests::TimeCheck.refuse_unless_free!(@coach, form.starts_at, form.ends_at)
        book(form, asked)
      end
    end

    # What New lesson shows about booking it as confirmed, with the time's check (LessonLinks::Check):
    # nil when there is nothing to say (no student of the coach's picked, an account switched off, a
    # time that can't be had, or a student with no credit in the sport). Otherwise { allowed: true,
    # button:, line:, question:, lines:, heading:, price_note: } with the words of the button, the sheet
    # that asks first, and the form's heading and price note, which then speak of both ways; or
    # { allowed: false, line: } with why it goes out as a lesson link.
    def self.offer(coach, params, now:)
      given = params[:student] || {}
      pair = coach.coach_students.includes(:learner, :payer).find_by(learner_id: given[:learner_id].to_s, payer_id: given[:payer_id].to_s)
      return if pair.nil? || [ pair.payer, pair.learner.user ].compact.any? { Identity::Access.refused?(_1) }

      form = LessonLinks::Form.new(coach, params, now: now, time_only: true)
      student_picks = params[:place_chosen_by] == "student"
      place = Place.find_by(id: params[:place_id].to_s.presence) unless student_picks
      asked = Asked.new(learner: pair.learner, payer: pair.payer, sport: form.sport, starts_at: form.starts_at,
                        minutes: form.duration_minutes, repeats: form.repeats, student_picks: student_picks,
                        quote: Surcharges.quote(coach, place))
      return if credit(coach, asked, now).none?

      why = why_not(coach, asked, now: now)
      return { allowed: false, line: why.last } if why

      name = Copy.first_name(pair.payer.name)
      paid = "#{Copy.duration(asked.minutes)} of #{name}'s #{asked.sport.name.downcase} credit"
      { allowed: true, button: BUTTON,
        line: "Has #{name} already agreed to this lesson? Book it as confirmed and #{name} doesn't need to accept. It is paid with #{paid}.",
        question: "Book this lesson as confirmed?",
        heading: "Send a lesson or book it as confirmed",
        price_note: "If you send it, #{name} sees the price before confirming. If you book it as confirmed, it is paid with #{paid}.",
        lines: [ "Only do this if #{name} has agreed to it. #{name} isn't asked to accept.",
                 "It is paid with #{paid}. No card is charged.",
                 "#{name} is told now and can cancel free for #{FREE_FOR.in_hours.to_i} hours. After that, your usual cancellation rules apply." ] }
    end

    # Why the lesson can't be booked as confirmed, [code, sentence], or nil when it can. The time
    # itself is TimeCheck's.
    def self.why_not(coach, asked, now:)
      name = Copy.first_name(asked.payer.name)
      day = asked.starts_at.in_time_zone.to_date
      if asked.repeats then [ "confirm_weekly", Copy.refusal("confirm_weekly") ]
      elsif asked.student_picks then [ "confirm_place", Copy.refusal("confirm_place") ]
      elsif asked.quote.cents.positive? then [ "confirm_distance", Copy.refusal("confirm_distance") ]
      elsif asked.starts_at < now + NOTICE then [ "confirm_notice", Copy.refusal("confirm_notice") ]
      elsif StudentHolidays.away_ids([ asked.learner.id ], coach, day).any?
        [ "confirm_away", "#{Copy.first_name(asked.learner.name)} is away on #{Copy.day(asked.starts_at)}, so this lesson can't be booked as confirmed." ]
      elsif BookingStop.stopped?(asked.payer) || (Payments.on? && UnpaidCharge.owing_by?(asked.payer))
        [ "confirm_unavailable", "This lesson can't be booked as confirmed for #{name} right now. #{LINK}" ]
      elsif (left = credit(coach, asked, now).minutes) < asked.minutes
        has = left.zero? ? "no #{asked.sport.name.downcase} credit with you" : "#{Copy.duration(left)} of #{asked.sport.name.downcase} credit left"
        [ "confirm_credit", "#{name} has #{has}, which doesn't cover this lesson. #{LINK}" ]
      end
    end

    def self.credit(coach, asked, now)
      Credits.balance(payer_id: asked.payer.id, coach_profile_id: coach.id, sport_id: asked.sport.id, now: now)
    end
    private_class_method :credit

    # "Chloe's lesson on Fri 18 Dec, 9:00 am is booked. Lisa has been told and can cancel free until
    # Thu 17 Dec, 9:00 am.": the end of the 24 hours, or of the coach's own window when that is later.
    def self.booked_line(lesson)
      "#{Copy.first_name(lesson.learner.name)}'s lesson on #{Copy.day_time(lesson.starts_at)} is booked. " \
        "#{Copy.first_name(lesson.payer.name)} has been told and can cancel free until #{Copy.day_time(lesson.cancellation_window_closes_at)}."
    end

    private

    # The lesson an earlier, identical request booked.
    def booked_already(asked)
      Lesson.find_by(coach_profile: @coach, learner: asked.learner, payer: asked.payer, sport: asked.sport, created_via: VIA,
                     status: "confirmed", starts_at: asked.starts_at, ends_at: asked.starts_at + asked.minutes.minutes)
    end

    def book(form, asked)
      lesson = Lesson.create!(**LessonLinks::Create.lesson_columns(@coach, form, asked.quote), learner: asked.learner, payer: asked.payer,
                              starts_at: form.starts_at, ends_at: form.ends_at, status: "confirmed", created_via: VIA,
                              free_cancel_until: @now + FREE_FOR)
      # Credits only: whatever the balance said, the lesson stands only with all of it reserved.
      unless Lesson.where(id: lesson.id).pick(:reserved_credit_minutes) == lesson.duration_minutes
        refuse("confirm_credit", "#{Copy.first_name(asked.payer.name)}'s credit doesn't cover this lesson. #{LINK}")
      end

      Requests::DeclineCompeting.call(@coach, starts_at: lesson.starts_at, ends_at: lesson.ends_at, except: lesson, now: @now)
      Notify.record(user: asked.payer, kind: "lesson_booked_by_coach", lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            free_until: lesson.cancellation_window_closes_at.in_time_zone.iso8601 })
      lesson
    end

    def refuse(code, message)
      raise Requests::Refused.new(code, message)
    end
  end
end
