module LessonLinks
  # The coach sends a lesson or a series as a link (spec, "Payment links" and "New students"). The
  # lesson waits for the student (waiting_for_student, created_via payment_link); a series waits too,
  # with a lesson for each of its first 4 weeks whose time is free (Check#free_weeks), and an end
  # date when it stops where one of the coach's weekly classes starts (Check#ends_on). For a new
  # student the learner is "New student", with no account and no payer, until someone claims the link.
  # The coach's two notes go on every lesson made now; the title and place go on the series as well.
  # A place the coach picked gives the lesson its distance charge (Surcharges); one left to the
  # student, or only typed, gives none.
  # Whoever pays is told at once (lesson_link_sent); nobody is for a new student, who isn't known yet.
  # tell: false when something else tells them (Chat::LessonCard's message).
  # Refused as Check refuses, and with shown_changed when the price isn't the one the form showed (shown, Check's). The time isn't held: other students can still book it until the student
  # confirms (design Link-share).
  class Create
    NEW_STUDENT = "New student".freeze

    def initialize(coach_profile, params, now:, tell: true)
      @coach = coach_profile
      @params = params
      @now = now
      @tell = tell
    end

    # The link made.
    def call
      CoachLock.with(@coach) do
        @form = Form.new(@coach, @params, now: @now)
        student_picks = @form.place_chosen_by == "student"
        @quote = Surcharges.quote(@coach, @form.place)
        check = Check.new(@form, quote: @quote, student_picks: student_picks)
        refusal = check.call[:refusal]
        raise Requests::Refused.new(refusal[:code], refusal[:message]) if refusal

        Shown.check!(@params[:shown]&.to_s, Check.shown(@form, @quote), Copy.refusal("lesson_costs_other"))
        learner = @form.student.learner || Learner.create!(name: NEW_STUDENT)
        payer = @form.student.payer
        record = @form.repeats ? make_series(learner, payer, check) : make_lesson(learner, payer, @form.starts_at)
        link = LessonLink.create!(coach_profile: @coach, (record.is_a?(Lesson) ? :lesson : :recurring_series) => record,
                                  for_child: @form.student.for_child, place_chosen_by: @form.place_chosen_by)
        self.class.tell(link) if @tell
        link
      end
    end

    # Tells whoever pays that the lesson waits for them (spec, "Notifications": at once, then the reminders).
    def self.tell(link)
      lesson = link.first_lesson
      return if lesson.payer.nil? || lesson.payer_id == link.coach_profile.user_id   # as Reminders::Waiting

      Notify.record(user: lesson.payer, kind: "lesson_link_sent", lesson: lesson, series: lesson.recurring_series,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601 })
    end

    # What New lesson's form gives a lesson, whoever it is for and whenever it starts: also a lesson
    # the coach books as confirmed (Lessons::BookConfirmed).
    def self.lesson_columns(coach, form, quote)
      { coach_profile: coach, sport: form.sport, location_name: form.location_name, place: form.place,
        location_detail: form.location_detail, court_booker: form.court_booker, title: form.title,
        coach_note_for_student: form.note_for_student, coach_private_note: form.private_note,
        rate_cents: form.rate_cents, **coach.booked_settings, **quote.columns }
    end

    # The same for a weekly lesson: its weekday and time are its first lesson's.
    def self.series_columns(coach, form, quote)
      local = form.starts_at.in_time_zone
      { coach_profile: coach, sport: form.sport, weekday: local.to_date.cwday, start_minute: local.hour * 60 + local.min,
        duration_minutes: form.duration_minutes, starts_on: local.to_date, location_name: form.location_name,
        place: form.place, location_detail: form.location_detail, court_booker: form.court_booker, title: form.title,
        rate_cents: form.rate_cents, **coach.booked_settings, **quote.columns }
    end

    private

    def make_lesson(learner, payer, starts_at, series: nil)
      Lesson.create!(**self.class.lesson_columns(@coach, @form, @quote), learner: learner, payer: payer,
                     recurring_series: series, series_usual_starts_at: (starts_at if series),
                     starts_at: starts_at, ends_at: starts_at + @form.duration_minutes.minutes,
                     status: "waiting_for_student", created_via: "payment_link")
    end

    def make_series(learner, payer, check)
      series = RecurringSeries.create!(**self.class.series_columns(@coach, @form, @quote), learner: learner, payer: payer,
                                       ends_on: check.ends_on, status: "waiting_for_student")
      check.free_weeks.each { make_lesson(learner, payer, _1, series: series) }
      series
    end
  end
end
