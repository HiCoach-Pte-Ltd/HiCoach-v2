module Coach
  # One lesson as the coach's lesson details screen shows it: the lesson card, the details around it,
  # its latest reschedule request, its cancellation with any waiver, and what the coach can do next.
  # Times are ISO 8601 Singapore time; sentences come from LessonDetailLines.
  class LessonDetails
    def initialize(coach_profile, lesson, now: Time.current)
      @coach = coach_profile
      @lesson = lesson
      @now = now
      @payment = Lessons::Payment.new(lesson, now: now, confirming: lesson.payer)
      @cancellation = lesson.cancellation
    end

    def call
      card_missing = Payments::CardGrace.missing_ids([ @lesson ], now: @now).include?(@lesson.id)
      {
        lesson: LessonCard.call(@lesson, previous_note: previous_notes.private_note,
                                         rain: Rain::Cards.for([ @lesson ], now: @now)[@lesson.id], card_missing: card_missing),
        card_missing_line: (Payments::CardGrace.coach_line(@lesson) if card_missing),
        title: LessonDetailLines.title(@lesson),
        sport_name: @lesson.sport.name,
        court_booker: @lesson.court_booker,
        place: Places.shown(@lesson),
        payment: payment,
        surcharge: LessonDetailLines.surcharge(@lesson),
        notes: notes,
        original_starts_at: moved_from,
        make_up_line: LessonDetailLines.make_up(@lesson),
        series: series,
        reschedule: reschedule,
        cancellation: cancellation,
        weather: weather,
        student_weather: student_weather,
        no_show: no_show,
        student_no_show: student_no_show,
        lost_hold: lost_hold,
        disagreement: disagreement_page.box,
        disagree: disagreement_page.form,
        refund: refund,
        cancel: cancel,
        link: link,
        edit: edit,
        learner: { id: @lesson.learner_id, name: @lesson.learner.name },
        calendar_file_url: (LessonCalendarFile.url(@lesson) if LessonCalendarFile.offered?(@lesson, now: @now)),
        actions: actions
      }
    end

    private

    # Its first time, while it is at another: one only made shorter or longer didn't move.
    def moved_from
      first = @lesson.original_starts_at
      iso(first) if first && first != @lesson.starts_at
    end

    def iso(time) = LessonCard.iso(time)

    # Open (waiting or confirmed), charged (completed, or a charged cancellation), or not charged (a
    # free cancellation, a declined or lapsed request). A projection, used while payments are off.
    def payment_state
      if @lesson.status == "completed" || @cancellation&.charged? then :charged
      elsif %w[cancelled declined].include?(@lesson.status) then :not_charged
      elsif @lesson.status == "waiting_for_student" then :waiting
      else :open
      end
    end

    # The coach's two notes are the lesson's own, or else the notes from the student's previous
    # lesson (PreviousNotes); private_from and for_student_from then say which lesson's ("Sat 5 Dec").
    # for_student_hidden: whoever pays can't open that lesson, so their page leaves its note out (Student::LessonPage):
    # someone no longer the child's parent, about a lesson the other parent booked.
    def notes
      private_before = previous_notes.private_note
      for_student_before = previous_notes.note_for_student
      { private: @lesson.coach_private_note.presence || private_before&.text,
        for_student: @lesson.coach_note_for_student.presence || for_student_before&.text,
        from_student: @lesson.student_note_for_coach.presence,
        private_from: private_before && Copy.day(private_before.from),
        for_student_from: for_student_before && Copy.day(for_student_before.from),
        for_student_hidden: for_student_before.present? && @lesson.payer.present? && !Family.member?(@lesson.payer, for_student_before.lesson) }
    end

    def previous_notes
      @previous_notes ||= PreviousNotes.new(@lesson, now: @now)
    end

    # While payments are on and part is paid by card, the line and the note under it say what has
    # really happened on the card (LessonCardMoney); otherwise the line is the projection.
    # credit_left: what the payer can still book with, "Lisa has 2 h of tennis credit left, expires
    # 31 Oct 2027", or nil with none. Nil too when the line says what was left right after this lesson: a second
    # figure under it would be the same one again, or another one once more credit is used.
    def payment
      @payment_hash ||= begin
        money = LessonCardMoney.new(@lesson, @payment, now: @now).call
        state = money&.state || payment_state
        earlier = Payments::TakenEarly.earlier_credit(@lesson)
        { credit_minutes: @payment.credit_minutes, card_cents: @payment.card_cents,
          # A lesson paid with credit in the old app says the credit, like any other (Joshua, 23 Dec 2026).
          line: (Copy.old_app_paid(@lesson) || (Copy::OLD_APP_HANDLED if @lesson.money_unclear_in_old_app?) if @payment.credit_minutes.zero?) ||
                (LessonDetailLines.payment(@payment, state: state, card_cents: money&.cents, back_minutes: back_minutes, bank_minutes: bank_minutes,
                                                    given_minutes: (@lesson.credit_batches - earlier - kept).sum(&:minutes), left: left_then,
                                                    earlier: Payments::TakenEarly.earlier_line(@lesson)) unless money_in_old_app?),
          note: Copy.sentences([ LessonDetailLines.payment_note(money&.note, payer: @payment.payer_first_name, at: money&.at,
                                                                               cents: money&.note_cents, hicoach_pays: @lesson.disagreement&.hicoach_pays? || false),
                                 (LessonDetailLines.payment_note(:taken_over, payer: @payment.payer_first_name, cents: money.over_cents) if money&.over_cents),
                                 LessonDetailLines.promo_note(@payment), earned_note(money), moved_credit_note, paid_there_note ].compact.join(" ").presence),
          credit_left: (credit_left unless left_said?(state)) }
      end
    end

    # What the coach got for a lesson the card alone paid, once it is charged and nothing else happened to the money (P56).
    # Read from the wallet: left out when that isn't what the fee leaves of the charge, as with a HiCoach code, which has
    # words of its own.
    def earned_note(money)
      return unless money&.state == :charged && money.note.nil? && @payment.credit_minutes.zero?

      earned = CoachEarning.where(lesson_id: @lesson.id).sum(:amount_cents)
      LessonDetailLines.earned(earned, money.cents - earned) if earned.positive? && earned == @lesson.fee.coach_receives_cents(money.cents)
    end

    # Credit from the old app pays the coach nothing here (Credits::Settle pays for package credit alone), so say why
    # the wallet doesn't grow. Nil when it went back to the student.
    def moved_credit_note
      return if back_minutes || @lesson.credit_uses.none? { _1.credit_batch.source == "moved" }

      Wallet::MOVED_CREDIT
    end

    # The same for one paid for there on a card. Credit has its own words.
    def paid_there_note
      Wallet::PAID_THERE if @payment.credit_minutes.zero? && Lesson.paid_there_taught_here.exists?(@lesson.id)
    end

    def left_said?(state) = left_then && !%i[waiting open to_pay held taken taken_waiting].include?(state) && back_minutes != 0

    def left_then = Credits.left_then(@lesson, back_minutes.to_i)

    # Of the credit that came free, what the payer's bank took with the package's payment.
    def bank_minutes
      return 0 unless back_minutes && @cancellation

      Credits.uses_with_bank(@lesson, on: Credits.today(@cancellation.cancelled_at)).sum(&:minutes)
    end

    # Of the credit a lesson that didn't go ahead had, what can be booked with again; nil for a lesson that used it.
    def back_minutes
      return unless Credits::Settle.gone_back?(@lesson)
      return @payment.credit_minutes unless @cancellation

      back = Credits.back_minutes(@lesson, on: Credits.today(@cancellation.cancelled_at))
      # A lesson the coach cancelled, that was on again since, can still have what came back that time.
      return back unless Credits::KEPT_REASONS.include?(@cancellation.reason)

      [ back + kept.select { ::Packages::Kept.bank_minutes(_1).zero? }.sum(&:minutes), @payment.credit_minutes ].min
    end

    # What was past its last day and came back for 4 weeks, as the coach cancelled (Settle#keep_expired).
    def kept = @lesson.credit_batches.select { _1.source == Credits::KEPT_SOURCE }

    def credit_left
      return unless @lesson.payer_id

      balance = Credits.balance(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id,
                                sport_id: @lesson.sport_id, now: @now)
      Credits.line(balance, sport_name: @lesson.sport.name, now: @now, owner: @payment.payer_first_name)
    end

    def series
      return @series if defined?(@series)

      @series = series_hash
    end

    def series_hash
      series = @lesson.recurring_series
      # A lesson left from a series that has ended (or never started) shows no series.
      return unless series&.status == "active"

      pattern = RescheduleLines.pattern_start(@lesson)
      { id: series.id,
        weekday: pattern.to_date.cwday, start_time: pattern.strftime("%H:%M"),
        repeats_line: LessonDetailLines.repeats(@lesson, series),
        until_choices: until_choices,
        skip_choices: skip_choices(series) }
    end

    SKIP_CHOICES = 12
    SKIP_SCAN_WEEKS = 52

    # The weeks the coach can skip: this lesson's own week first when it still can be, then the later
    # weeks, up to 12. A week is offered when the skipped_weeks endpoint would take it
    # (Coach::SeriesWeekSkip.skippable?).
    def skip_choices(series)
      occurrences = Series::Occurrences.new(series)
      first = @lesson.series_usual_starts_at.in_time_zone.to_date
      weeks = (0...SKIP_SCAN_WEEKS).filter_map do |i|
        date = first + 7 * i
        occurrence = occurrences.for_usual(date.in_time_zone + series.start_minute.minutes)
        [ date, occurrence ] if occurrence
      end
      lessons = occurrences.lessons_for(weeks.map(&:last))
      weeks.select { |_, occurrence| SeriesWeekSkip.skippable?(series, occurrence, lessons[occurrence.usual_starts_at], @now) }
           .first(SKIP_CHOICES)
           .map do |date, occurrence|
              lesson = lessons[occurrence.usual_starts_at]
              day = (lesson || occurrence).starts_at
              { date: date.iso8601, label: Copy.day(day),
                penalty_line: (SeriesWeekSkipLines.penalty(day) if lesson && SeriesWeekSkip.penalty_reason(lesson, @now)),
                shown: SeriesWeekSkip.shown(day, lesson, @now) }
            end
    end

    # The dates a change for a period can end on, each with what follows it (the next week's pattern).
    def until_choices
      name = Copy.first_name(@lesson.learner.name)
      SeriesChangeOptions.until_offered(@lesson).map do |date|
        { date: date.iso8601, label: Copy.day(RescheduleLines.week_start(@lesson, date)),
          caption: RescheduleLines.until_caption(name, RescheduleLines.week_start(@lesson, date + 7)) }
      end
    end

    def latest_request
      # A request the student took back isn't shown: it is as if it was never sent.
      @latest_request ||= @lesson.reschedule_requests.reject { _1.status == "withdrawn" }.max_by(&:created_at)
    end

    def reschedule
      request = latest_request
      return unless request

      skipped = request.reschedule_request_weeks.select { _1.choice == "skip" }
                       .map { _1.usual_starts_at.in_time_zone.to_date }.sort
      { id: request.id,
        requested_by: request.requested_by_id == @coach.user_id ? "coach" : "student",
        requested_by_name: person(request.requested_by),
        new_starts_at: iso(request.new_starts_at),
        new_ends_at: iso(request.new_ends_at),
        scope: request.scope,
        until_on: request.until_on&.iso8601,
        skipped_dates: skipped.map(&:iso8601),
        # Every time it offered, when it offered several (decided 7 Dec 2026); else nil.
        times: (request.times.map { { starts_at: iso(_1.starts_at), ends_at: iso(_1.ends_at), label: Copy.day_time(_1.starts_at) } } if request.several_times?),
        status: request.status,
        answered_at: (iso(request.answered_at) if request.answered_at),
        answered_by_name: person(request.answered_by),
        lines: LessonDetailLines.reschedule(request, @lesson, payment: @payment,
                                            waiting_for_student: request.status == "waiting" && request.requested_by_id == @coach.user_id) }
    end

    def cancellation
      c = @cancellation
      return unless c

      { reason: c.reason,
        note: c.note,
        detail: c.detail,
        detail_label: Copy.cancel_detail(c.reason, c.detail),
        cancelled_at: iso(c.cancelled_at),
        cancelled_by: cancelled_by(c),
        cancelled_by_name: person(c.cancelled_by),
        reason_line: reason_line(c),
        inside_window: c.inside_window,
        window_hours: @lesson.cancellation_window_hours,
        charged_line: (payment[:line] if c.charged?),
        waived_minutes: c.waived_minutes,
        waived_at: (iso(c.waived_at) if c.waived_at),
        waived_line: waived_line(c),
        waiver: waiver(c) }
    end

    # Who did it, by first name: the coach, or someone on the student's side. Nil when nobody did, and for
    # staff, whose names a coach isn't shown.
    def person(user)
      return unless user

      Copy.first_name(user.name) if user.id == @coach.user_id || user.id == @lesson.learner.user_id || Family.member?(user, @lesson)
    end

    # The coach's weather report, when there is one, and the credit that can be given back on top.
    def weather
      report = @lesson.weather_report
      return unless report

      { stopped_at: iso(report.stopped_at),
        played_minutes: report.played_minutes,
        unplayed_minutes: report.unplayed_minutes,
        line: LessonDetailLines.weather(report, payer: @payment.payer_first_name),
        waived_minutes: report.waived_minutes,
        waived_at: (iso(report.waived_at) if report.waived_at),
        waived_line: waived_line(report),
        waiver: waiver(report) }
    end

    # A student's weather report waiting for the coach's answer (agree_weather and decline_weather),
    # or nil.
    def student_weather
      report = waiting_student_weather
      return unless report

      { stopped_at: (iso(report.stopped_at) if report.stopped_at),
        reported_by: report.reported_by.name,
        answer_by: iso(report.answer_by),
        line: LessonDetailLines.student_weather(report, payer: @payment.payer_first_name, now: @now),
        answer_by_line: LessonDetailLines.student_weather_answer_by(report) }
    end

    def waiting_student_weather
      return @waiting_student_weather if defined?(@waiting_student_weather)

      report = @lesson.student_weather_report
      @waiting_student_weather = report if report&.answerable?
    end

    # A student's report that the coach didn't show up, waiting for the coach's answer (agree_no_show
    # and decline_no_show), or nil.
    def no_show
      report = waiting_no_show
      return unless report

      { reported_at: iso(report.reported_at),
        reported_by: report.reported_by.name,
        answer_by: iso(report.answer_by),
        line: LessonDetailLines.no_show(report, payer: @payment.payer_first_name),
        answer_by_line: LessonDetailLines.no_show_answer_by(report) }
    end

    def waiting_no_show
      report = @lesson.no_show_report
      report if report&.answerable?
    end

    # What the coach recorded about the student not showing up (StudentNoShows), or nil. The student
    # never sees it.
    def student_no_show
      return unless student_no_show?

      { recorded_at: iso(@lesson.student_no_show_at),
        line: LessonDetailLines.student_no_show(@lesson),
        note: LessonDetailLines.student_no_show_note(payer: @payment.payer_first_name) }
    end

    def student_no_show?
      return @student_no_show if defined?(@student_no_show)

      @student_no_show = StudentNoShows.recorded?(@lesson)
    end

    def disagreement_page
      @disagreement_page ||= Disagreements::Page.new(@lesson, side: "coach", viewer: @coach.user, now: @now)
    end

    # A hold lost close to the lesson, waiting for the coach to teach it or call it off (the lost_hold
    # endpoints), or nil.
    def lost_hold
      record = @lesson.lost_hold
      return unless record&.waiting? && record.unresolved?(@now)

      { answer_by: iso(@lesson.starts_at), line: LessonDetailLines.lost_hold(@payment),
        answer_by_line: LessonDetailLines.lost_hold_answer_by(@lesson) }
    end

    # The credit the coach can give back, or gave back, for a lesson they taught (CreditRefund); nil
    # for any other lesson, and once the 2 weeks are over with nothing given.
    def refund
      given = credit_refund
      return unless given && (given.waived_minutes || given.waivable?(now: @now))

      { waived_minutes: given.waived_minutes,
        waived_at: (iso(given.waived_at) if given.waived_at),
        waived_line: (LessonDetailLines.given_back(given.waived_at, given.waived_minutes, payer: @payment.payer_first_name) if given.waived_minutes),
        waiver: waiver(given) }
    end

    def credit_refund
      return @credit_refund if defined?(@credit_refund)

      @credit_refund = CreditRefund.for(@lesson, now: @now)
    end

    # What the cancel sheet offers while the lesson can be cancelled: the reasons for this lesson only
    # and, for a lesson of a running series, for this and all future lessons (in the sheet's order). A
    # lesson link the student has not accepted is withdrawn with no reason (withdraw: true).
    def cancel
      return unless cancellable?

      scopes = Lessons::CancelByCoach.all_later?(@lesson) ? Lessons::CancelByCoach::SCOPES : %w[this_lesson]
      { withdraw: Lessons::CancelByCoach.withdraw?(@lesson),
        reasons: scopes.index_with { Lessons::CancelByCoach.reasons_for(@lesson, scope: _1, now: @now) } }
    end

    def cancellable?
      Lessons::CancelByCoach::CANCELLABLE_STATUSES.include?(@lesson.status) && @lesson.starts_at > @now
    end

    def cancelled_by(cancellation)
      return unless cancellation.cancelled_by_id

      cancellation.cancelled_by_id == @coach.user_id ? "coach" : "student"
    end

    # For a lesson the coach cancelled because the student asked or for their own reason: whose
    # cancellation it counts as, which decides the charge. "Lisa asked to cancel: Feeling unwell.
    # Counts as Lisa's late cancellation."; "Your reason: Sick. Lisa isn't charged." For one the student
    # cancelled, what they gave: "Lisa's reason: Fever", or that it was late: "Inside your 24-hour
    # cancellation window". What happened when it was nobody's own cancellation (happened_words). Nil otherwise.
    # A week of a weekly lesson the coach skipped: "You skipped this week. Lisa isn't charged."; one whose time was
    # taken: "This week was skipped, because the time was taken. Lisa isn't charged."
    # For a holiday, whose and when: "For Lisa's holiday, Wed 23 – Tue 29 Dec. Counts as Lisa's late
    # cancellation."; "For your holiday, Sat 26 – Thu 31 Dec. Lisa isn't charged."
    # One HiCoach cancelled because an account was switched off (SwitchedOff): "HiCoach cancelled this
    # lesson. Nothing is charged.", never whose account.
    # When the money had been taken already and came back as credit, or HiCoach is still checking the payment, "isn't charged" and "Nothing is charged" are left out.
    def reason_line(cancellation)
      payer = @payment.payer_first_name
      return (came_back? || unsure? ? SwitchedOff::CANCELLED : SwitchedOff::LINE) if cancellation.reason == SwitchedOff::REASON

      why = [ Copy.cancel_detail(cancellation.reason, cancellation.detail), cancellation.note&.delete_suffix(".") ].compact.join(". ")
      by = cancelled_by(cancellation)
      return Copy.sentences("#{holiday_words(cancellation)}. #{charge_words(cancellation)}".strip) if %w[student_holiday coach_holiday].include?(cancellation.reason)
      happened = happened_words(cancellation)
      return happened if happened
      if by == "student"
        return Copy.sentences("#{Copy.first_name(cancellation.cancelled_by.name)}'s reason: #{why}") if why.present?

        return ("Inside your #{@lesson.cancellation_window_name}" if cancellation.inside_window && cancellation.reason == "student")
      end
      return Copy.sentences("#{week_skipped_words(by)} #{charge_words(cancellation)}".strip) if cancellation.reason == "week_skipped"
      return unless by == "coach" && %w[student coach].include?(cancellation.reason)

      said = if cancellation.reason == "coach" then ("Your reason: #{why}. " if why.present?)
      else why.present? ? "#{payer} asked to cancel: #{why}. " : "#{payer} asked to cancel. "
      end
      Copy.sentences("#{said}#{charge_words(cancellation)}".strip).presence
    end

    # Nobody cancelled a week whose time something else took.
    def week_skipped_words(by)
      return "You skipped this week." if by == "coach"

      @lesson.series_weeks.any? { _1.status == "skipped" && _1.reason == "taken" } ? "This week was skipped, because the time was taken." : "This week was skipped."
    end

    # What cancelled it when it wasn't a person's own cancellation, which has a reason of its own. The card
    # that couldn't be held is said beside the price (LessonCardMoney, hold_failed).
    def happened_words(cancellation)
      case cancellation.reason
      when "weather" then "For the weather"
      when "link_declined" then "The lesson was declined"
      when *LessonDetailLines::NEVER_AGREED.keys then LessonDetailLines::NEVER_AGREED[cancellation.reason]
      when "series_cancelled" then "The weekly lessons stopped: the payment couldn't be held #{Payments::HoldFailed::SERIES_LIMIT} times"
      end
    end

    # Nil when the money had been taken already and came back as credit: the payment's own line says so. Nil too for a
    # lesson cancelled in the old app (Cancellation#in_old_app?).
    def charge_words(cancellation)
      payer = @payment.payer_first_name
      return "Counts as #{payer}'s late cancellation." if cancellation.charged?
      return Copy.old_app_money_back_to(payer) if @lesson.old_app_money_back?

      "#{payer} isn't charged." unless came_back? || unsure? || cancellation.in_old_app?
    end

    # Cancelled in the old app, with no credit to say anything of.
    def money_in_old_app? = @cancellation&.in_old_app? && @payment.credit_minutes.zero?

    def came_back? = Payments::TakenEarly.came_back?(@lesson)

    # The payment's own line says that HiCoach is still checking it.
    def unsure? = Payments::TakenEarly.unsure?(@lesson)

    # A holiday removed since, or whose dates no longer have the lesson in them, leaves no dates to say.
    def holiday_words(cancellation)
      yours = cancellation.reason == "coach_holiday"
      holiday = yours ? cancellation.coach_holiday : cancellation.student_holiday
      dates = ", #{HolidayLines.range(holiday.starts_on, holiday.ends_on)}" if holiday&.covers?(@lesson.starts_at, @lesson.ends_at)
      "For #{yours ? 'your' : "#{Copy.first_name(@lesson.learner.name)}'s"} holiday#{dates}"
    end

    def waived_line(waivable)
      return unless waivable.waived_minutes && !@lesson.refunded_by_hicoach?

      LessonDetailLines.waived(waivable.waived_at, waivable.waived_minutes, payer: @payment.payer_first_name)
    end

    # The amounts the coach can give back, in 5-minute steps, while the cancellation, the weather
    # report or the taught lesson (anything Waivable) is waivable.
    def waiver(waivable)
      return unless can_waive?(waivable)

      max = waivable.waivable_max_minutes
      payer = @payment.payer_first_name
      weather = waivable.is_a?(WeatherReport)
      choices = waivable.waiver_choices
      # Said on the lowest amount, where the coach finds that it goes no lower.
      floor = LessonDetailLines.waiver_taken(waivable.waiver_taken_minutes, payer: payer) if choices.size < waivable.waiver_steps.size
      shut = LessonDetailLines.waiver_to_shut(@lesson.payer, payer: payer)
      { max_minutes: max,
        of_line: LessonDetailLines.waiver_of(max),
        current_minutes: waivable.waived_minutes,
        options: choices.map do |minutes|
          LessonDetailLines.waiver_option(minutes, payer: payer, current_minutes: waivable.waived_minutes, floor: (floor if minutes == choices.first), shut: shut,
                                          whole_late_cancellation: waivable.is_a?(Cancellation) && waivable.reason == "student" && minutes == @lesson.duration_minutes,
                                          whole_weather: (weather || waivable.is_a?(CreditRefund)) && minutes == max)
        end }
    end

    def can_waive?(waivable) = waivable&.waivable?(now: @now) && !waivable.waiver_with_the_bank?

    # A lesson link still waiting for the student (designs Link-waiting and Link-share): who it waits
    # for, what that means, and how to share it again. nil otherwise.
    def link
      return unless @lesson.status == "waiting_for_student"

      link = @lesson.lesson_link || @lesson.recurring_series&.lesson_link
      return unless link

      who = @lesson.payer&.name || "the new student"
      first = @lesson.payer ? Copy.first_name(@lesson.payer.name) : "the new student"
      ends_at = link.first_lesson.ends_at
      LessonLinks::Share.call(link).merge(
        waiting_line: "Waiting for #{who} to accept",
        lines: [ "Other students can still book this time until #{first} accepts.",
                 "If #{first} hasn't accepted by the end of the lesson, #{Copy.time(ends_at)} on #{Copy.day(ends_at)}, " \
                 "the link closes." ]
      )
    end

    # Whether the coach can change the title, notes, place and who books the court (Lessons::EditDetails),
    # and for which lessons: this one, or all later ones too for a running series. nil when they can't.
    def edit
      return unless Lessons::EditDetails::EDITABLE_STATUSES.include?(@lesson.status) && @lesson.ends_at > @now

      { scopes: series ? Lessons::EditDetails::SCOPES : [ "this_lesson" ], price: Lessons::LowerPrice.new(@lesson, now: @now).form }
    end

    def actions
      status = @lesson.status
      not_started = @lesson.starts_at > @now
      [
        ("reschedule" if status == "confirmed" && not_started && @lesson.reschedule_requests.none? { _1.status == "waiting" } &&
                         !RescheduleOptions.series_change_waiting?(@lesson, covering_only: true)),
        ("message" if status == "confirmed"),
        ("report_weather" if status == "confirmed" && @lesson.ends_at > @now && @lesson.weather_report.nil? && !waiting_student_weather &&
                          !waiting_no_show),
        ("agree_weather" if waiting_student_weather),
        ("decline_weather" if waiting_student_weather),
        ("agree_no_show" if waiting_no_show),
        ("decline_no_show" if waiting_no_show),
        ("student_no_show" if StudentNoShows.open?(@lesson, now: @now)),
        ("undo_student_no_show" if student_no_show? && StudentNoShows.in_time?(@lesson, now: @now)),
        ("cancel" if cancellable?),
        ("waive" if can_waive?(@cancellation) || can_waive?(@lesson.weather_report) || can_waive?(credit_refund)),
        ("skip_week" if series&.dig(:skip_choices)&.any?),
        # A holiday for this student, for lessons with this coach (spec, "A coach's holiday for one
        # student", Joshua, 9 Dec 2026).
        ("student_holiday" if status == "confirmed" && not_started)
      ].compact
    end
  end
end
