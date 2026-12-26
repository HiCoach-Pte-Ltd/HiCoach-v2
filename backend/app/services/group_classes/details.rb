module GroupClasses
  # A group class as the coach sees it: what was set, how many have joined, what each student pays
  # by class size, and how to share it. Times are ISO 8601 Singapore time. A week of a weekly class
  # has repeats_line ("Every Wednesday", or "Every Wednesday until Wed 31 Mar 2027"; null for a
  # one-off class), counts the students in that week, and shares the weekly class's one link.
  #   students        who is in it, in the order they joined: learner_name, learner_age ("9 this
  #                   year" for a child whose birth year is known), and payer_name when a
  #                   parent pays; pays_monthly when a month paid before monthly payments were
  #                   taken out covers this class; unpaid_line "Not paid yet" while the place is owed
  #                   for, without the reason; dispute_line what the bank did since the payment was
  #                   disputed, as a lesson's screen says it
  #   can_cancel      whether the coach can still cancel it: open and not started
  #   cancel_choices  what Cancel asks, each {scope, label, reasons}: "this_class", and for a
  #                   weekly class "all_later" too; empty when it can't be cancelled. reasons are
  #                   the ones the coach picks from for that scope, each {reason, label,
  #                   penalty_line, details}: "weather" (one class only, from 2 hours before it
  #                   starts) and "other", the coach not being able to make it. penalty_line says
  #                   what the reason does to the coach's penalty points, or is null. details are
  #                   the whys the coach can add, each {detail, label}; weather has none. reasons
  #                   is empty when nobody is in the classes: no reason is asked for
  #   edit_choices    which classes a new title or description can be for (EditWords), each {scope, label}: one for a
  #                   one-off class; empty once it is over or cancelled
  #   cancel_line     under the choices: who is told and that nobody is charged
  #   late_cancels    each student who cancelled late and pays for their place (LateCancel.about), with
  #                   the coach's choice about them while there is one
  #   waiting_list    who is in line for a place, first in line first, as students; waiting_line says
  #                   how it works, or is null when nobody is. A weekly class has one list
  #   listed          true when anyone can find it, on the coach's booking page; false when only people
  #                   with the link can. The same for every week of a weekly class, as hidden_from is:
  #                   the names of the students it is hidden from (Hiding)
  #   no_show_reports  each student's report that the coach didn't show up, which decides for the whole class (NoShows), and
  #                   each problem reported after the class about a place without one (Disagreements),
  #                   {id, learner_name, line, answer_by_line, disagreement, disagree}: id is the place's, and
  #                   answer_by_line is null once the coach has answered. disagreement and disagree are what a lesson's
  #                   details have (Coach::LessonDetails): what each side wrote about that place, and the form
  #   student_weather  a student's weather report waiting for the coach's answer, which is for the whole class
  #                   (Weather::AnswerStudentReport), {id, learner_name, line, answer_by_line}: id is the place's; else null
  #   can_report_weather  whether the coach can say now that weather stopped it (WeatherStop)
  #   weather_line    what the students pay when weather stopped it partway, else null (nobody pays when the coach missed it)
  #   cancelled_line  why a cancelled class isn't happening, else null
  #   can_share       false once a one-off class has started, as nobody can join it any more. A weekly class's one
  #                   link still opens its later weeks
  #   calendar_file_url  "Add to calendar" (LessonCalendarFile): this one class's calendar file, else null
  module Details
    # When a class too small to run is first checked: this time on the day before it (MinimumCheck).
    MINIMUM_CHECK = "8 pm".freeze

    # When the class is checked a second time, in words ("2 hours before it starts", "10 pm the
    # night before"), or nil when 8 pm the night before is its only check (GroupClass#window_check_at).
    def self.second_check(group_class)
      return unless group_class.window_check_at

      minute = group_class.cancellation_night_before_minute
      return "#{CancellationWindow.clock(minute)} the night before" if minute

      hours = group_class.cancellation_window_hours
      "#{hours} #{'hour'.pluralize(hours)} before it starts"
    end

    # When a class made now at the time form gives would first be checked, for the coach's form: "8 pm the night
    # before", the second check when that has passed, or nil when it is too soon for either and runs with any number.
    def self.first_check(form, now:)
      made = GroupClass.new(starts_at: form.starts_at, ends_at: form.ends_at, created_at: now,
                            **form.coach.booked_settings.slice(:cancellation_window_hours, :cancellation_night_before_minute))
      if made.night_check_ahead? then "#{MINIMUM_CHECK} the night before"
      elsif made.window_check_ahead? then second_check(made)
      end
    end

    # For a class whose second check is the only one it still gets.
    def self.second_check_only(group_class)
      "It is checked #{second_check(group_class)}: if fewer are in it then, it is cancelled and nobody is charged."
    end

    # A class with fewer students than it needs and no check left to cancel it, such as one made for the same day:
    # "This class runs with however many join. With fewer than 2 students, each pays S$60." nil for any other class,
    # once it is over, and when it needs only one student.
    def self.any_number_line(group_class, now:)
      return if group_class.min_students == 1
      return unless group_class.runs_with_any? && group_class.ends_at > now && group_class.counted < group_class.min_students

      which = group_class.weekly? ? "The class on #{Copy.day(group_class.starts_at)}" : "This class"
      "#{which} runs with however many join. With fewer than #{group_class.min_students} students, each pays " \
        "#{Copy.money(Price.cents(group_class, 0))}."
    end

    NOT_PAID = "Not paid yet".freeze

    # What someone in line picked, under their name.
    WAY_LINES = { "automatic" => "Joins automatically", "tell" => "Asked to be told" }.freeze

    def self.call(group_class, now: Time.current) = list([ group_class ], now: now).first

    # The same for each of a coach's classes, with what they need read for all of them at once.
    def self.list(classes, now: Time.current)
      reads = DetailReads.new(classes, now: now)
      classes.map { one(_1, reads, now) }
    end

    def self.one(group_class, reads, now)
      places = group_class.shown_places.select { _1.status == "confirmed" }.sort_by { [ _1.created_at, _1.id ] }
      joined = places.size
      late = LateCancel.list(group_class, now: now)
      waiting = group_class.to_come?(now) ? reads.waits(group_class) : []
      { id: group_class.id, title: group_class.shown_title, sport_name: group_class.sport.name,
        starts_at: group_class.starts_at.in_time_zone.iso8601, ends_at: group_class.ends_at.in_time_zone.iso8601,
        location_name: group_class.location_name, place: Places.shown(group_class),
        rain: reads.rain(group_class), description: group_class.description,
        prerequisite: group_class.prerequisite, status: group_class.status,
        repeats_line: group_class.group_class_series&.repeats_line,
        capacity: group_class.capacity, min_students: group_class.min_students, joined: joined,
        joined_line: group_class.joined_line(joined), lines: shown_lines(group_class, joined, places, reads, now),
        rates: group_class.to_come?(now) ? Price.rows(group_class) : [],
        students: places.map { student(_1, now) }, waiting_list: waiting.map { student(_1, now).merge(way_line: WAY_LINES.fetch(_1.way)) },
        waiting_line: waiting_line(waiting.size), listed: group_class.anyone?, hidden_from: reads.hidden_from(group_class),
        can_cancel: group_class.to_come?(now), cancel_choices: cancel_choices(group_class, reads, now),
        edit_choices: EditWords.scopes(group_class, now: now).map { { scope: _1, label: scope_label(group_class, _1) } },
        change_terms: change_terms(group_class, reads, now),
        cancel_line: cancel_line(joined + late.size, waiting.size, monthly: places.any?(&:monthly)), cancelled_line: cancelled_line(group_class),
        late_cancels: late, no_show_reports: no_show_reports(places, now), student_weather: student_weather(group_class, now), can_report_weather: WeatherStop.open?(group_class, joined: joined, now: now),
        weather_line: (WeatherStop.line(group_class) unless group_class.missed_by_coach?),
        calendar_file_url: (LessonCalendarFile.url(group_class) if reads.calendar_file?(group_class)),
        can_share: group_class.to_come?(now) || group_class.weekly?, link: Share.call(group_class) }
    end

    # who: a place in the class, or someone in line for one.
    def self.student(who, now)
      { learner_name: who.learner.name, learner_age: Copy.learner_age(who.learner, now),
        payer_name: (who.payer.name if who.learner.user_id != who.payer_id),
        pays_monthly: who.is_a?(GroupClassPlace) && who.monthly,
        unpaid_line: (NOT_PAID if who.is_a?(GroupClassPlace) && who.owed_to_coach?),
        dispute_line: (dispute_line(who) if who.is_a?(GroupClassPlace)) }
    end

    # "Lisa disputed this payment and the bank took it back. S$60 is off your wallet, and goes back if the dispute is won."
    # Nothing for money that paid for nothing and went back (Payments::PlaceMoneyBack): it was never the coach's.
    def self.dispute_line(place)
      charged = CardPayment.taken(place)
      note, cents = Coach::LessonCardMoney.dispute_note(charged) if charged && charged.status != "returned"
      Coach::LessonDetailLines.payment_note(note, payer: Copy.first_name(place.payer.name), cents: cents) if note
    end

    def self.no_show_reports(places, now)
      places.filter_map do |place|
        report = place.no_show_report unless place.no_show_report&.status == "withdrawn"
        next unless report || place.disagreement

        words = NoShowWords.new(report) if report
        waits = report&.answerable?
        page = Disagreements::Page.for(place, side: "coach", viewer: place.group_class.coach_profile.user, now: now)
        { id: place.id, learner_name: place.learner.name, line: waits ? words.coach_line : (words&.settled_line || NoShowWords.after_class_line(place)), answer_by_line: (words.answer_by_line if waits),
          disagreement: page.box, disagree: page.form }
      end
    end

    def self.student_weather(group_class, now)
      report = group_class.waiting_weather_report or return
      words = StudentWeatherWords.new(report, now: now)
      { id: report.group_class_place_id, learner_name: report.learner.name, line: words.coach_line, answer_by_line: words.answer_by_line }
    end

    # What the list does with a place that opens, for the coach.
    def self.waiting_line(waiting)
      return if waiting.zero?

      "When a place opens, the first in line who chose to join automatically gets it, until 3 hours before the class. " \
        "The others are told, and the first to join gets it."
    end

    def self.cancel_choices(group_class, reads, now)
      return [] unless group_class.to_come?(now)
      return [ cancel_choice(group_class, "this_class", "Cancel this class", reads, now) ] unless group_class.weekly?

      %w[this_class all_later].map { cancel_choice(group_class, _1, scope_label(group_class, _1), reads, now) }
    end

    # What "Change price or place" starts from (ChangeTerms): the change planned already, else today's. nil when the class
    # can't be changed like that. line: what is planned, or nil.
    def self.change_terms(group_class, reads, now)
      return unless ChangeTerms.open?(group_class, now: now)

      series = group_class.group_class_series
      wanted = series.terms_on(series.next_on || now.in_time_zone.to_date)
      { rates: Rates.new(wanted[:rates]).rows(from: series.min_students, up_to: series.capacity, minutes: series.duration_minutes),
        location_name: wanted[:location_name], place_id: wanted[:place_id], location_detail: wanted[:location_detail],
        starts_on: series.next_on&.iso8601, earliest_on: PriceChange.earliest_rise_on(now).iso8601,
        line: [ series.change_line, *series.held_lines(reads.coming_weeks(group_class), but: !series.next_on.nil?) ].compact.join(" ").presence }
    end

    # Which classes a change is for.
    def self.scope_label(group_class, scope)
      return "This and all future classes" if scope == "all_later"

      group_class.weekly? ? "Just this class (#{Copy.day(group_class.starts_at)})" : "This class"
    end

    def self.cancel_choice(group_class, scope, label, reads, now)
      classes = scope == "all_later" ? reads.later_weeks(group_class) : [ group_class ]
      joined = reads.joined_counts
      reasons = Cancel.reasons_for(group_class, scope: scope, joined: classes.sum { joined[_1.id] }, now: now)
      { scope: scope, label: label,
        reasons: reasons.map do |reason|
          { reason: reason, label: Cancel::LABELS.fetch(reason), penalty_line: Cancel.penalty_line(classes, joined, reason: reason, now: now),
            details: Cancel.details_for(reason).map { |detail, words| { detail: detail, label: words } },
            shown: Cancel.shown(classes, joined, kind: Cancel::KINDS.fetch(reason), now: now) }
        end }
    end

    # "Its 3 students are told, and nobody is charged.", or "Nobody has joined yet, so nobody is told."
    # told: the students in it, and those who cancelled late, who then don't pay either. waiting: how
    # many are on the list that ends with it ("The 2 on the waiting list are told too."). monthly:
    # someone in it pays monthly.
    def self.cancel_line(told, waiting, monthly:)
      return "Nobody has joined yet, so nobody is told." if told.zero?

      line = "#{told == 1 ? 'Its student is' : "Its #{told} students are"} told, and nobody is charged#{' for it' if monthly}."
      line += " Anyone who pays monthly gets that part of their month back, unless you cancel for the weather." if monthly
      return line if waiting.zero?

      "#{line} The #{waiting == 1 ? 'one' : waiting} on the waiting list #{waiting == 1 ? 'is' : 'are'} told too."
    end

    def self.cancelled_line(group_class)
      return unless group_class.status == "cancelled"

      point = " You got 1 penalty point." if group_class.penalty_point
      back = monthly_back_line(group_class)
      told = told_line(group_class.shown_places.size)
      case group_class.cancelled_reason
      when "holiday" then "Cancelled for your holiday. #{told}#{back}#{point}"
      when "too_few" then "#{too_few_line(group_class)}#{back}"
      when "starter" then starter_line(group_class)
      when "starter_card"
        others = group_class.places.confirmed.count
        after = others.zero? ? "Nobody was charged." : "The other #{others == 1 ? 'student was' : 'students were'} told, and nobody was charged."
        "The payment for #{Copy.first_name(group_class.started_by.name)}, who started this class, couldn't be held. #{after}"
      when SwitchedOff::REASON then "#{SwitchedOff::CLASS_LINE}#{back}"
      when "weather" then "You cancelled this class for the weather. #{told}#{back}"
      else
        why = " Your reason: #{group_class.cancelled_why}." if group_class.cancelled_why
        "You cancelled this class. #{told}#{back}#{point}#{why}"
      end
    end

    # students: those who were in it, and those who had cancelled late and then paid nothing.
    def self.told_line(students)
      return "Nobody was in it." if students.zero?

      "#{students == 1 ? 'Its student was' : 'The students were'} told, and nobody was charged."
    end

    # "Priya, who started this class, cancelled it. The other students were told, and nobody else pays."
    def self.starter_line(group_class)
      name = Copy.first_name(group_class.started_by.name)
      late = group_class.places.late.find_by(learner_id: group_class.started_by_id)
      "#{name}, who started this class, cancelled it. " +
        (late ? "It was late, so #{Copy.money(late.late_charge_cents)} is charged for #{name}'s place. Nobody else pays." : "Nobody was charged.")
    end

    # For a class a student started (GroupClasses::FromRequest): who, who books the court, and
    # the distance charge in the prices.
    def self.started_lines(group_class)
      return [] unless group_class.started_by

      name = Copy.first_name(group_class.started_by.name)
      court = { "student" => "#{name} books the court.", "coach" => "You book the court." }[group_class.request&.court_booker]
      [ "#{name} started this class. If #{name} cancels it, it's cancelled for everyone.", court,
        ("The prices include your #{Copy.money(group_class.surcharge_cents)} distance charge, split among the students." if group_class.surcharge_cents.positive?) ]
    end

    # What they wrote when they asked. The app runs the lines together, so it comes last.
    def self.starter_note(group_class)
      note = group_class.request&.student_note_for_coach.presence if group_class.started_by
      "#{Copy.first_name(group_class.started_by.name)}'s note: #{note}" if note
    end

    # What a cancelled class means for the students in it who pay monthly, or nil when nobody does.
    def self.monthly_back_line(group_class)
      return unless group_class.places.confirmed.where(monthly: true).exists?
      return " Students who pay monthly get nothing back for it." if group_class.cancelled_reason == "weather"

      " Students who pay monthly get that part of their month back."
    end

    # "Cancelled: fewer than 3 students had joined by 8 pm the night before. Nobody was charged.",
    # or, for the second check, "Cancelled: fewer than 3 students were in it when your cancellation
    # window closed. Nobody was charged."
    def self.too_few_line(group_class)
      "Cancelled: #{too_few(group_class.min_students, window: group_class.window_checked_at.present?)}. Nobody was charged."
    end

    # Why a check cancelled it, also in the coach's notice. A class that needs one student is only cancelled with
    # nobody in it.
    def self.too_few(minimum, window:)
      return "#{minimum > 1 ? "fewer than #{minimum} students were" : 'nobody was'} in it when your cancellation window closed" if window

      "#{minimum > 1 ? "fewer than #{minimum} students" : 'nobody'} had joined by #{MINIMUM_CHECK} the night before"
    end

    # Once it has started or is cancelled nobody can join, so what is said while it fills goes; once it has ended, only that is said.
    def self.shown_lines(group_class, joined, places, reads, now)
      return [ ended_line(group_class, joined, places) ] if group_class.ends_at <= now

      filling = [ *lines(group_class, joined, now), group_class.change_line(reads.coming_weeks(group_class)), Price.least_line(group_class) ] if group_class.to_come?(now)
      [ *started_lines(group_class), *(filling || on_line(group_class, joined, places)), starter_note(group_class) ].compact
    end

    # "Each student pays S$50." once it has started, in place of the prices by class size.
    def self.on_line(group_class, joined, places)
      pays_line(group_class, joined) unless group_class.status != "open" || joined.zero? || unpriced?(group_class, places)
    end

    # No one price: weather_line says what they pay, a month paid for it, nobody pays, or a report the coach is asked
    # about decides it.
    def self.unpriced?(group_class, places)
      group_class.weather_stopped_at || places.any?(&:monthly) || group_class.missed_by_coach? ||
        group_class.waiting_weather_report || places.any? { _1.no_show_report&.answerable? }
    end

    def self.pays_line(group_class, joined)
      "#{joined == 1 ? 'Its student' : 'Each student'} pays #{Copy.money(Price.final_cents(group_class))}."
    end

    # "This class has ended. Each student pays S$50." weather_line says what they pay when weather stopped it, and
    # no_show_reports that nobody pays when the coach didn't show up.
    def self.ended_line(group_class, joined, places)
      # One who cancelled late can still pay, so "Nobody joined" would be wrong.
      return "This class has ended. Everyone who joined cancelled." if joined.zero? && group_class.shown_places.any?(&:late?)
      return "This class has ended. Nobody joined." if joined.zero?
      return "This class has ended with fewer students than it needs. HiCoach asks you whether it was held before anyone pays." if WasHeld.unknown?(group_class)
      return "This class has ended." if unpriced?(group_class, places)

      "This class has ended. #{pays_line(group_class, joined)}"
    end

    # What the coach should know while the class fills:
    #   "Other students can still book this time until the first student joins."
    #   "Needs at least 3 students. If fewer have joined by 8 pm the night before, the class is
    #   cancelled and nobody is charged."
    # For a weekly class:
    #   "This time is held for the class every week, so nobody else can book it."
    #   "Needs at least 3 students each week. A week with fewer by 8 pm the night before is
    #   cancelled, and nobody is charged for it."
    # When the class's cancellation window closes later than 8 pm the night before, either is
    # followed by "It is checked again 2 hours before it starts, when your cancellation window closes." A class
    # no check can cancel any more says what being too small means then (any_number_line).
    def self.lines(group_class, joined, now)
      minimum = group_class.min_students
      again = second_check(group_class)
      again = " It is checked again #{again}, when your cancellation window closes." if again
      return [ *weekly_lines(minimum, again), any_number_line(group_class, now: now) ] if group_class.weekly?

      needs = if minimum <= 1 then nil
      elsif group_class.runs_with_any? then any_number_line(group_class, now: now)
      elsif !group_class.night_check_ahead? then "Needs at least #{minimum} students. #{second_check_only(group_class)}"
      else "Needs at least #{minimum} students. If fewer have joined by #{MINIMUM_CHECK} the night before, " \
           "the class is cancelled and nobody is charged.#{again}"
      end
      [ ("Other students can still book this time until the first student joins." if joined.zero?), needs ]
    end

    def self.weekly_lines(minimum, again)
      [ "This time is held for the class every week, so nobody else can book it.",
        ("Needs at least #{minimum} students each week. A week with fewer by #{MINIMUM_CHECK} the night before is " \
         "cancelled, and nobody is charged for it.#{again}" if minimum > 1) ]
    end
    private_class_method :one, :student, :no_show_reports, :student_weather, :waiting_line, :shown_lines, :on_line, :unpriced?, :pays_line, :ended_line, :lines, :weekly_lines, :cancel_choices, :cancel_choice, :cancel_line, :cancelled_line, :monthly_back_line, :told_line, :too_few_line, :started_lines, :starter_note, :starter_line
  end
end
