module Coach
  # The one shape a lesson takes in every coach endpoint (Home, Schedule, Requests...).
  # Times are ISO 8601 Singapore time, e.g. "2026-12-12T09:00:00+08:00".
  class LessonCard
    # previous_note: the private note from the student's previous lesson (a PreviousNotes::Note),
    # shown when the lesson has none of its own. rain: what the card says about rain (Rain::Cards).
    # money: true where the card shows what a card-paid lesson earns (LessonMoney): Home, Schedule,
    # the lesson lists and Requests. credit: what those cards say about the credit that pays for the
    # lesson (LessonCredit), when a list has already read it.
    # now: the year a child's age is counted in (Copy.learner_age).
    # card_missing: whether the card says "card missing" (Payments::CardGrace); the lists and the
    # lesson details work it out, other screens leave it false.
    def self.call(lesson, previous_note: nil, rain: nil, money: false, credit: nil, card_missing: false, now: Time.current)
      credit ||= LessonCredit.for([ lesson ], now: now)[lesson.id] if money
      new(lesson, previous_note: previous_note, rain: rain, money: money, credit: credit, card_missing: card_missing, now: now).call
    end

    # The cards of a list of lessons, as Home and Schedule show them: each with the student's
    # previous private note when it shows one, read for the whole list in one query, and with the
    # rain forecast for a lesson within 24 hours, with what a card-paid lesson earns, and with how
    # far its package is for one that credit pays for.
    def self.for_list(lessons, now:)
      previous = PreviousNotes.private_for(lessons, now: now)
      rain = Rain::Cards.for(lessons, now: now)
      credit = LessonCredit.for(lessons, now: now)
      missing = Payments::CardGrace.missing_ids(lessons, now: now)
      ActiveRecord::Associations::Preloader.new(records: lessons, associations: [ :unpaid_charge, { recurring_series: :series_periods } ]).call
      lessons.map do
        new(_1, previous_note: previous[_1.id], rain: rain[_1.id], money: true, credit: credit[_1.id],
                card_missing: missing.include?(_1.id), now: now).call
      end
    end

    # A series request has no lesson yet: this is the card for the lesson it would start with,
    # in the same shape (id is the series id, "series" also carries the first date).
    def self.for_series(series, now: Time.current)
      starts_at = series.first_starts_at
      card(id: series.id, starts_at: starts_at, ends_at: starts_at + series.duration_minutes.minutes,
           learner: series.learner, payer: series.payer,
           location_name: series.location_name, location_detail: series.location_detail, private_note: nil, status: "waiting_for_coach",
           late_cancellation: false, weather_stopped: false, series: { weekday: series.weekday, starts_on: starts_at.to_date.iso8601 },
           reschedule: nil, money: LessonMoney.for_series(series), now: now)
    end

    # The one place the shape is written down, so a lesson and a series occurrence cannot drift apart.
    def self.card(id:, starts_at:, ends_at:, learner:, payer:, location_name:, location_detail:, private_note:,
                  status:, late_cancellation:, series:, expired: false, new_student_title: nil, weather_stopped: false, reschedule:, private_note_from: nil, rain: nil, money: nil,
                  credit: nil, card_missing: false, now: Time.current)
      {
        id: id,
        starts_at: iso(starts_at),
        ends_at: iso(ends_at),
        learner_name: learner.name,
        # "9 this year" for a child whose birth year is known (spec, "Parents and children"), else nil.
        learner_age: Copy.learner_age(learner, now),
        # Named only when someone other than the learner pays (a parent). A link for a new student has
        # no payer until it is claimed.
        payer_name: (payer.name if payer && learner.user_id != payer.id),
        location_name: location_name,
        # With its "Court or meeting point": "Kallang Tennis Centre · Court 3".
        place_line: Places.words(location_name, location_detail),
        private_note: private_note,
        # "Sat 5 Dec" when private_note is the note from the student's previous lesson, else nil.
        private_note_from: private_note_from,
        status: status,
        late_cancellation: late_cancellation,
        # Cancelled because nobody answered in time: it was never booked, so the app says "Expired".
        expired: expired,
        # The title the coach typed, on a lesson for somebody new who has no name yet, so that two of them
        # can be told apart; else nil.
        new_student_title: new_student_title,
        # Weather stopped play (the coach's report, or a student's the coach accepted). The status is
        # unchanged (confirmed, then completed once charged); the app says "Stopped by weather" for both.
        weather_stopped: weather_stopped,
        # NEA's forecast and the rain check (Rain::Cards), or nil: no picked place, more than 24
        # hours ahead, or nothing known.
        rain: rain,
        # What a card-paid lesson earns, or what the student still owes for one that is over (LessonMoney), or
        # nil: not on this screen, paid with credit, or over and settled.
        money: money,
        # How far the lesson's package is, and what it puts in the wallet (LessonCredit), or nil: not
        # on this screen, no credit pays for it, or over.
        credit: credit,
        # The payer's card didn't move from the old app and the lesson's hold is waiting for one
        # (Payments::CardGrace), so the coach can remind them.
        card_missing: card_missing,
        series: series,
        reschedule: reschedule
      }
    end

    def self.iso(time)
      time.in_time_zone.iso8601
    end

    def initialize(lesson, previous_note: nil, rain: nil, money: false, credit: nil, card_missing: false, now: Time.current)
      @lesson = lesson
      @previous_note = previous_note
      @rain = rain
      @money = money
      @credit = credit
      @card_missing = card_missing
      @now = now
    end

    def call
      self.class.card(id: @lesson.id, starts_at: @lesson.starts_at, ends_at: @lesson.ends_at,
                      learner: @lesson.learner, payer: @lesson.payer,
                      location_name: @lesson.location_name, location_detail: @lesson.location_detail,
                      private_note: @lesson.coach_private_note.presence || @previous_note&.text,
                      private_note_from: @previous_note && Copy.day(@previous_note.from),
                      status: @lesson.status, late_cancellation: late_cancellation?, expired: @lesson.expired?,
                      new_student_title: new_student_title,
                      weather_stopped: @lesson.weather_report.present?, series: series,
                      reschedule: reschedule, rain: @rain, money: (LessonMoney.for(@lesson) if @money), credit: @credit,
                      card_missing: @card_missing, now: @now)
    end

    private

    def new_student_title
      @lesson.title.presence if @lesson.payer_id.nil? && @lesson.learner.name == LessonLinks::Create::NEW_STUDENT
    end

    def late_cancellation?
      cancellation = @lesson.cancellation
      cancellation.present? && cancellation.late?
    end

    def series
      # A lesson left from a series that has ended shows no series, as its details.
      series = @lesson.recurring_series
      { weekday: RescheduleLines.pattern_start(@lesson).to_date.cwday } if series&.status == "active"
    end

    # The proposed new time while a request is waiting for an answer, and who asked: a request from
    # the student is the coach's to answer, so the app marks it as needing them.
    def reschedule
      request = @lesson.reschedule_requests.select { _1.status == "waiting" }.max_by(&:created_at)
      return unless request

      { new_starts_at: self.class.iso(request.new_starts_at), new_ends_at: self.class.iso(request.new_ends_at),
        requested_by: request.requested_by_id == @lesson.coach_profile.user_id ? "coach" : "student" }
    end
  end
end
