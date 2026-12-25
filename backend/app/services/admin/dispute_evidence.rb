module Admin
  # A disputed lesson's or group class place's evidence in one page, for staff to print or save as a PDF and
  # send in Airwallex (spec, "Chargebacks", 7 Dec 2026: "Evidence is kept for every lesson: booking,
  # acceptance, calendar events, chat and reports"). Read only: the page shows what HiCoach recorded; it
  # decides nothing.
  #
  # A disputed package payment gets the same page from its purchase: what was bought and paid, what became
  # of its credit, the lessons that hold or used that credit, and the same chat.
  class DisputeEvidence
    # One lesson that holds or used credit of the disputed package: the minutes, and what became of the lesson.
    Use = Data.define(:lesson, :minutes, :outcome)
    # The chat from this long before the booking was made, so the messages that led to it are in.
    CHAT_FROM = 30.days
    # shortcut: the latest 300 messages of that stretch; page them if a dispute's chat is ever longer.
    CHAT_SHOWN = 300
    PLACE_STATUSES = { "confirmed" => "Has a place", "paying" => "Paying for the place",
                       "giving" => "Being given the place", "cancelled" => "Left the class" }.freeze

    # The bank reads this. HiCoach has no record of who came to a class, so one that wasn't cancelled is only said to be that.
    CLASS_STATUSES = { "open" => "Class not cancelled", "taken" => "Another booking took the class's time",
                       "cancelled" => "Class cancelled" }.freeze

    attr_reader :dispute, :lesson, :place, :purchase

    # now: when the page is read, for whether a package's credit is past its last day.
    def initialize(dispute, now:)
      @dispute = dispute
      @now = now
      @purchase = dispute.package_purchase
      @payment = dispute.card_payment
      @lesson = @payment&.lesson
      @place = @payment&.group_class_place
      # The lesson, or the group class the disputed place is in: what the history and calendars are of.
      @record = @lesson || @place&.group_class
    end

    def group_class = @place&.group_class
    def learner = (@lesson || @place).learner
    def payer = (@purchase || @lesson || @place).payer
    def coach = (@purchase || @record).coach_profile.user
    def what
      return @lesson ? "lesson" : "group class" unless @purchase

      @purchase.package? ? "package" : "payment"
    end

    # What became of the package's credit, from its batch and the lessons' uses of it.
    def credit
      batch = @purchase.credit_batch
      used, held = batch.credit_uses.reject(&:returned?).partition { _1.status == "used" }.map { |uses| uses.sum(&:minutes) }
      # The batch counts what a dispute holds with what went back to the card (Packages::Chargeback); each
      # dispute keeps its own part.
      taken = @purchase.card_disputes.sum(:credit_minutes)
      paid_back = batch.paid_back_minutes - taken
      [ minutes_line("Credit bought", batch.minutes),
        LessonMoney::Line.new(label: "Last day to book with it", value: Copy.day_year(batch.given_up_from || batch.expires_on)),
        minutes_line("Used by lessons", used),
        minutes_line("Held by booked lessons", held),
        minutes_line(if batch.given_up_from then "Unused, given up by closing the account"
                     elsif batch.expires_on < Credits.today(@now) then "Unused, past its last day"
                     else "Unused, free to book"
                     end, batch.left_minutes),
        (minutes_line("Unused, taken while the bank has the payment", taken) if taken.positive?),
        (minutes_line("Unused, paid back to the card", paid_back) if paid_back.positive?) ].compact
    end

    # The lessons that hold or used the package's credit, the earliest first. A lesson that gave its credit
    # back (cancelled free, or declined) is not one of them.
    def lessons
      @purchase.credit_batch.credit_uses.where.not(status: "returned")
               .includes(lesson: [ :learner, :cancellation, :no_show_report, :credit_batches ])
               .sort_by { _1.lesson.starts_at }
               .map { Use.new(lesson: _1.lesson, minutes: _1.minutes, outcome: outcome(_1)) }
    end

    def status
      return Reasons.state(@lesson) if @lesson

      [ CLASS_STATUSES.fetch(group_class.status), PLACE_STATUSES.fetch(@place.status, @place.status).downcase_first ].join(", ")
    end

    # The coach's earnings are left out, as on a package's evidence: HiCoach's own bookkeeping, not the bank's.
    # A class has no LessonMoney: what the card paid for the place, and a late cancellation's charge.
    def money
      # Taken where it was only to be held, or for what was paid already: no charge says it.
      # Where HiCoach doesn't know when the card paid, the day is when it was recorded: it can have paid days before.
      nothing = @payment.paid_for_nothing?
      left = @payment.left_over_payment
      taken = LessonMoney::Line.new(label: "Taken from the card", value: Copy.money(@payment.taken_cents), at: left&.taken_at || left&.created_at,
                                    word: ("recorded" unless left&.taken_at)) if nothing
      return [ taken, *LessonMoney.new(@lesson).payer_lines ].compact if @lesson

      [ taken || LessonMoney::Line.new(label: "Charged to the card", value: Copy.money(@payment.charged_cents.to_i), at: @payment.taken_early_at || @payment.settled_at),
        (LessonMoney::Line.new(label: "Late cancellation charge", value: Copy.money(@place.late_charge_cents)) if @place.late_charge_cents),
        *ClassPlaceMoney.new(@place).at_airwallex ].compact
    end

    # What had gone back to the card already, or Airwallex is sending, for the bank: Airwallex's number is the receipt.
    # A package's are with the package.
    def refunds = @payment ? @payment.card_refunds.reject { _1.failed? || _1.status == "starting" }.sort_by(&:created_at) : []

    # Why the class's place and title are left out, or nil: whoever started the class chose them (GroupClasses::FromRequest), so
    # they can be another family's home and words. HiCoach doesn't record which of a child's two parents it was.
    def place_left_out
      return unless group_class&.started_by_id
      return "Place left out, because another student chose it." if group_class.started_by_id != learner.id

      "Place left out, because another parent may have chosen it." if group_class.places.where(learner: learner).where.not(payer: payer).exists?
    end

    def history = LessonTimeline.new(@record, named: named, learner: learner).rows

    # When HiCoach wrote the lesson or class into someone's "HiCoach" calendar, and where. Of a class, not the other
    # students' calendars.
    def calendar_events
      events = CalendarEvent.where(record_type: @record.class.name, record_id: @record.id).includes(calendar_connection: :user).order(:created_at)
      @place ? events.where(calendar_connections: { user_id: named }).references(:calendar_connections) : events
    end

    # Whose calendar it is. Of a lesson, a child's other parent can have it too.
    def calendar_of(event) = event.calendar_connection.user.then { named.include?(_1.id) ? _1.name : "Another parent" }

    # The student of a lesson paid with a package's credit: the payer or a child of theirs, as in Admin::DataCopy.
    def student_of(lesson)
      @family ||= payer.learners.ids + ::Family.child_ids(payer)
      @family.include?(lesson.learner_id) ? lesson.learner.name : "Another student"
    end

    # The weather, no-show and disagreement reports (LessonReports) and staff changes, oldest first. A class place has
    # its student's own reports and a disagreement about it: the class's weather stop and who left are in its history.
    def reports
      return [] if @purchase
      return LessonReports.place(@place) unless @lesson

      changes = @lesson.lesson_changes.includes(:staff).map do |change|
        LessonReports::Row.new(at: change.created_at, what: "Changed by HiCoach (#{change.staff.name})", text: change.reason)
      end
      (LessonReports.new(@lesson).rows + changes).sort_by(&:at)
    end

    # The chat between the payer and the coach, or nil when they never wrote.
    def chat
      return @chat if defined?(@chat)

      @chat = Conversation.find_by(coach_profile_id: (@purchase || @record).coach_profile_id, person_id: payer&.id)
    end

    # Its messages from CHAT_FROM before the booking or the purchase was made, oldest first. The caller logs
    # the opening.
    def messages
      return [] unless chat

      made = @purchase&.created_at || @place&.created_at || @lesson.events.first&.at || @lesson.created_at
      chat.messages.where(created_at: (made - CHAT_FROM)..).includes(:sender).order(created_at: :desc, id: :desc).limit(CHAT_SHOWN).to_a.reverse
    end

    private

    # The bank asks about one payment: of the people in it, the page names whoever paid, the student and the coach.
    def named = @named ||= [ payer&.id, learner.user_id, coach.id ].compact

    def minutes_line(label, minutes) = LessonMoney::Line.new(label: label, value: Copy.duration(minutes))

    # What became of a lesson with the package's credit, with any credit given back for it since, a
    # student's report that the coach didn't show up, and the coach's record that the student didn't.
    def outcome(use)
      lesson = use.lesson
      back = lesson.credit_batches.sum(&:minutes)
      report = lesson.no_show_report
      [ went(use, lesson), ("#{Copy.credits(back)} given back" if back.positive?),
        ("the student reported that the coach didn't show up, and #{LessonReports.answer(report)}" if report),
        ("the coach recorded that the student didn't show up" if lesson.student_no_show_at) ].compact.join("; ")
    end

    # A lesson that holds the credit is still booked. One that used it went ahead, or was cancelled with a
    # charge: late, or for weather (Cancellations::Rules.charged?). Anything else reads as its status does
    # on the Lessons page.
    def went(use, lesson)
      return "Booked" if use.reserved? && lesson.status == "confirmed"
      return "Taught" if lesson.status == "completed"
      return "Cancelled late" if lesson.cancellation&.late?
      return "Cancelled for weather" if lesson.cancellation&.reason == "weather"

      Reasons.state(lesson)
    end
  end
end
