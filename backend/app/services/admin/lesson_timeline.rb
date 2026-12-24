module Admin
  # A lesson's or group class's history for the admin panel (LessonEvent), each step in words with
  # who did it and, for an answer or a cancellation seen, how long it took (ResponseClock). A lesson
  # made before the history began (9 Dec 2026) shows when it was made and cancelled, marked so.
  class LessonTimeline
    Row = Data.define(:at, :what, :who, :took, :old)

    def initialize(record)
      @record = record
      @class = record.is_a?(GroupClass)
    end

    def rows
      events = LessonEvent.for(@record).in_order.includes(:user).to_a
      rows = events.empty? ? old_rows : events.map { row(_1, events) }
      (rows + waived).sort_by.with_index { |row, i| [ row.at, i ] }
    end

    private

    def row(event, events)
      Row.new(at: event.at, what: what(event), who: who(event), took: took(event, events), old: false)
    end

    def what(event)
      data = event.data
      case event.kind
      when "made" then made_words(data)
      when "accepted" then data["from"] == "waiting_for_student" ? "Student confirmed the lesson link" : "Coach accepted"
      when "declined" then data["reason"] == "link_declined" ? "Student declined the lesson link" : "Coach declined"
      when "back_on" then charged_after_all?(event) ? "Back on (HiCoach decided to charge it after all)" : "Back on (a holiday was removed or changed)"
      when "moved" then "Moved from #{time(data['from'])} to #{time(data['to'])}"
      when "cancelled" then cancelled_words(data)
      when "expired" then "Nobody answered in time"
      when "taken" then "Another booking took the time"
      when "withdrawn" then "Student took the request back"
      when "joined" then "#{Learner.find_by(id: data['learner'])&.name || 'A student'} joined"
      when "left"
        "#{Learner.find_by(id: data['learner'])&.name || 'A student'} left#{' for a holiday' if data['holiday']}#{' (the payment couldn\'t be held)' if data['reason'] == 'card'}" \
          "#{" (late: #{Copy.money(data['late_charge_cents'])} to pay, if nobody takes the place)" if data['late_charge_cents']}"
      when "counted"
        "Coach chose that #{Learner.find_by(id: data['learner'])&.name || 'the student'} #{data['counts'] ? 'still counts' : "doesn't count"}"
      when "weather" then "Weather stopped it at #{time(data['stopped_at'])}, #{data['played_minutes']} min count as played"
      when "seen" then "Seen"
      end
    end

    def made_words(data)
      return "Class made" if @class

      case data["status"]
      when "waiting_for_coach" then "Booking asked for"
      when "waiting_for_student" then "Lesson link sent"
      else "Lesson made (#{Reasons::MADE[data['created_via']]})"
      end
    end

    def cancelled_words(data)
      if data["reason"] == SwitchedOff::REASON
        return !@class && Payments::TakenEarly.came_back?(@record) ? SwitchedOff::SENTENCE_ONLY : SwitchedOff::SENTENCE
      end

      why = Reasons.cancelled(data["reason"], data["detail"])
      why.empty? ? "Cancelled" : "Cancelled (#{why})"
    end

    # The coach gave credit back on a late cancellation: "Coach waived the late cancellation: 30 min of the 1 h given
    # back as credit".
    # shortcut: only the amount as it is now, with the day of its last change, as nothing keeps the earlier ones; record
    # each change as a LessonEvent when staff need them.
    def waived
      late = @record.cancellation unless @class
      return [] unless late&.late? && late.waived_minutes

      all = Copy.duration(@record.duration_minutes)
      given = late.waived_minutes == @record.duration_minutes ? "all #{all}" : "#{Copy.duration(late.waived_minutes)} of the #{all}"
      [ Row.new(at: late.waived_at, what: "Coach waived the late cancellation: #{given} given back as credit", who: late.waived_by&.name, took: nil, old: false) ]
    end

    # A lesson cancelled because the coach didn't show up, booked again by staff's decision (Disagreements::ChargeAfterAll).
    # Its lesson is over by then, so no holiday can bring it back later.
    def charged_after_all?(event)
      !@class && @record.disagreement&.outcome == "charged" && event.at >= @record.ends_at
    end

    def who(event)
      return event.user.name if event.user
      return @record.disagreement.decided_by&.name if event.kind == "back_on" && charged_after_all?(event)
      return "HiCoach" if event.kind.in?(%w[cancelled expired taken])

      nil
    end

    # How long an answer took since the request, or a cancellation was seen since it happened.
    def took(event, events)
      since = case event.kind
      when "accepted", "declined", "expired" then events.find { _1.kind == "made" }
      when "seen" then events.select { _1.kind.in?(LessonEvent::ENDING_KINDS) && _1.at <= event.at }.last
      end
      ResponseClock.words(ResponseClock.seconds(since.at, event.at)) if since
    end

    def old_rows
      rows = [ Row.new(at: @record.created_at, what: @class ? "Class made" : "Made", who: nil, took: nil, old: true) ]
      cancelled_at = @class ? @record.cancelled_at : @record.try(:cancellation)&.cancelled_at
      rows << Row.new(at: cancelled_at, what: "Cancelled", who: nil, took: nil, old: true) if cancelled_at
      rows
    end

    def time(text) = text && Time.iso8601(text).in_time_zone("Asia/Singapore").strftime("%a %-d %b, %-l:%M %P")
  end
end
