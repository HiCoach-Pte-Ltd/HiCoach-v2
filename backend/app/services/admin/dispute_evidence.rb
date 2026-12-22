module Admin
  # A disputed lesson's or group class place's evidence in one page, for staff to print or save as a PDF and
  # send in Airwallex (spec, "Chargebacks", 7 Dec 2026: "Evidence is kept for every lesson: booking,
  # acceptance, calendar events, chat and reports"). Read only: the page shows what HiCoach recorded; it
  # decides nothing.
  #
  # A disputed package payment gets the same page from its purchase: what was bought and paid, what became
  # of its credit, the lessons that hold or used that credit, and the same chat.
  class DisputeEvidence
    Report = Data.define(:at, :what, :text)
    # One lesson that holds or used credit of the disputed package: the minutes, and what became of the lesson.
    Use = Data.define(:lesson, :minutes, :outcome)
    # The chat from this long before the booking was made, so the messages that led to it are in.
    CHAT_FROM = 30.days
    # shortcut: the latest 300 messages of that stretch; page them if a dispute's chat is ever longer.
    CHAT_SHOWN = 300
    PLACE_STATUSES = { "confirmed" => "Has a place", "paying" => "Paying for the place",
                       "giving" => "Giving the place up", "cancelled" => "Left the class" }.freeze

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
    def what = @purchase ? "package" : @lesson ? "lesson" : "group class"

    # What became of the package's credit, from its batch and the lessons' uses of it.
    def credit
      batch = @purchase.credit_batch
      used, held = batch.credit_uses.reject(&:returned?).partition { _1.status == "used" }.map { |uses| uses.sum(&:minutes) }
      # The batch counts what a dispute holds with what went back to the card (Packages::Chargeback); each
      # dispute keeps its own part.
      taken = @purchase.card_disputes.sum(:credit_minutes)
      paid_back = batch.paid_back_minutes - taken
      [ minutes_line("Credit bought", batch.minutes),
        LessonMoney::Line.new(label: "Last day to book with it", value: Copy.day_year(batch.expires_on)),
        minutes_line("Used by lessons", used),
        minutes_line("Held by booked lessons", held),
        minutes_line(batch.expires_on < Credits.today(@now) ? "Unused, past its last day" : "Unused, free to book", batch.left_minutes),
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
      return @lesson.status.tr("_", " ").capitalize if @lesson

      [ "Class #{group_class.status == 'taken' ? 'held' : group_class.status}", PLACE_STATUSES.fetch(@place.status, @place.status).downcase_first ].join(", ")
    end

    # A class has no LessonMoney: what the card paid for the place, and a late cancellation's charge.
    def money
      return LessonMoney.new(@lesson).lines if @lesson

      [ LessonMoney::Line.new(label: "Charged to the card", value: Copy.money(@payment.charged_cents.to_i)),
        (LessonMoney::Line.new(label: "Late cancellation charge", value: Copy.money(@place.late_charge_cents)) if @place.late_charge_cents) ].compact
    end

    def history = LessonTimeline.new(@record).rows

    # When HiCoach wrote the lesson or class into someone's "HiCoach" calendar, and where.
    def calendar_events
      CalendarEvent.where(record_type: @record.class.name, record_id: @record.id).includes(calendar_connection: :user).order(:created_at)
    end

    # The weather, no-show and disagreement reports and staff changes, oldest first. A class has none of
    # these: its weather stop and who left are in its history.
    def reports
      return [] unless @lesson

      rows = []
      if (report = @lesson.weather_report)
        rows << Report.new(at: report.reported_at, what: "Coach's weather report",
                           text: "Stopped at #{time(report.stopped_at)}: #{report.played_minutes} min played, " \
                                 "#{report.unplayed_minutes} min not played#{waived(report)}")
      end
      if (report = @lesson.student_weather_report)
        rows << Report.new(at: report.reported_at, what: "Student's weather report",
                           text: [ ("stopped at #{time(report.stopped_at)}" if report.stopped_at), answer(report) ].compact.join(", ").upcase_first)
      end
      if (report = @lesson.no_show_report)
        rows << Report.new(at: report.reported_at, what: "Coach didn't show up, reported by the student", text: answer(report).upcase_first)
      end
      if @lesson.student_no_show_at
        rows << Report.new(at: @lesson.student_no_show_at, what: "Student didn't show up, recorded by the coach",
                           text: "The coach's own record: the student isn't told of it, and the charge doesn't depend on it")
      end
      if (disagreement = @lesson.disagreement)
        rows << Report.new(at: disagreement.opened_at, what: "Disagreement opened by the #{disagreement.side}", text: disagreement.reason)
        rows << Report.new(at: disagreement.replied_at, what: "Reply", text: disagreement.reply) if disagreement.replied_at
        rows << Report.new(at: disagreement.decided_at, what: "HiCoach's decision", text: disagreement.decision) if disagreement.decided_at
      end
      @lesson.disagreement_files.where.not(attached_at: nil).find_each do |file|
        rows << Report.new(at: file.attached_at, what: "File from the #{file.side}", text: file.name)
      end
      @lesson.lesson_changes.includes(:staff).find_each do |change|
        rows << Report.new(at: change.created_at, what: "Changed by HiCoach (#{change.staff.name})", text: change.reason)
      end
      rows.sort_by(&:at)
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

    def minutes_line(label, minutes) = LessonMoney::Line.new(label: label, value: Copy.duration(minutes))

    # What became of a lesson with the package's credit, with any credit given back for it since, a
    # student's report that the coach didn't show up, and the coach's record that the student didn't.
    def outcome(use)
      lesson = use.lesson
      back = lesson.credit_batches.sum(&:minutes)
      report = lesson.no_show_report
      [ went(use, lesson), ("#{Copy.credits(back)} given back" if back.positive?),
        ("the student reported that the coach didn't show up, and #{answer(report)}" if report),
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

      lesson.status.tr("_", " ").capitalize
    end

    def time(at) = at.in_time_zone("Asia/Singapore").strftime("%-l:%M %P")

    def waived(report)
      report.waived_at ? "; #{report.waived_minutes} min waived by the coach" : ""
    end

    ANSWERS = { "waiting" => "the coach hasn't answered yet", "declined" => "the coach said no",
                "withdrawn" => "the student took it back", "closed" => "the lesson was cancelled another way first" }.freeze

    def answer(report)
      return ANSWERS.fetch(report.status) unless report.status == "accepted"
      return "nobody answered in time, so it stood" unless report.answered_at

      "the coach agreed on #{report.answered_at.in_time_zone('Asia/Singapore').strftime('%a %-d %b, %-l:%M %P')}"
    end
  end
end
