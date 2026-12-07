module LessonLinks
  # The coach sends a lesson or a series as a link (spec, "Payment links" and "New students"). The
  # lesson waits for the student (waiting_for_student, created_via payment_link); a series waits too,
  # with a lesson for each of its first 4 weeks whose time is free (Check#free_weeks). For a new
  # student the learner is "New student", with no account and no payer, until someone claims the link.
  # The coach's two notes go on every lesson made now; the title and place go on the series as well.
  # Refused as Check refuses. The time isn't held: other students can still book it until the student
  # confirms (design Link-share).
  class Create
    NEW_STUDENT = "New student".freeze
    # The cancellation window every lesson has until coaches can set their own (slice 6).
    CANCELLATION_WINDOW_HOURS = 24

    def initialize(coach_profile, params, now:)
      @coach = coach_profile
      @params = params
      @now = now
    end

    # The link made.
    def call
      CoachLock.with(@coach) do
        @form = Form.new(@coach, @params, now: @now)
        check = Check.new(@form)
        refusal = check.call[:refusal]
        raise Requests::Refused.new(refusal[:code], refusal[:message]) if refusal

        learner = @form.student.learner || Learner.create!(name: NEW_STUDENT)
        payer = @form.student.payer
        record = @form.repeats ? make_series(learner, payer, check.free_weeks) : make_lesson(learner, payer, @form.starts_at)
        LessonLink.create!(coach_profile: @coach, (record.is_a?(Lesson) ? :lesson : :recurring_series) => record,
                           for_child: @form.student.for_child, place_chosen_by: @form.place_chosen_by)
      end
    end

    private

    def make_lesson(learner, payer, starts_at, series: nil)
      Lesson.create!(coach_profile: @coach, sport: @form.sport, learner: learner, payer: payer,
                     recurring_series: series, series_usual_starts_at: (starts_at if series),
                     starts_at: starts_at, ends_at: starts_at + @form.duration_minutes.minutes,
                     location_name: @form.location_name, court_booker: @form.court_booker, title: @form.title,
                     coach_note_for_student: @form.note_for_student, coach_private_note: @form.private_note,
                     status: "waiting_for_student", created_via: "payment_link", rate_cents: @form.rate_cents,
                     cancellation_window_hours: CANCELLATION_WINDOW_HOURS)
    end

    def make_series(learner, payer, weeks)
      local = @form.starts_at.in_time_zone
      series = RecurringSeries.create!(coach_profile: @coach, sport: @form.sport, learner: learner, payer: payer,
                                       weekday: local.to_date.cwday, start_minute: local.hour * 60 + local.min,
                                       duration_minutes: @form.duration_minutes, starts_on: local.to_date,
                                       status: "waiting_for_student", location_name: @form.location_name,
                                       court_booker: @form.court_booker, title: @form.title, rate_cents: @form.rate_cents,
                                       cancellation_window_hours: CANCELLATION_WINDOW_HOURS)
      weeks.each { make_lesson(learner, payer, _1, series: series) }
      series
    end
  end
end
