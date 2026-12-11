module Cancellations
  # The cancel sheet's outcome sentences for one lesson: what the payer is charged or gets back,
  # the penalty point, and the calendar line. Wording is approved in the slice 2 plan
  # ("Wording changes" and "Undrawn copy"); the app shows the lines as given.
  class OutcomeLines
    def self.for(lesson:, decision:, payment:, coach_connected:, student_connected:)
      new(lesson, decision, payment).lines(coach_connected: coach_connected, student_connected: student_connected)
    end

    def initialize(lesson, decision, payment)
      @lesson = lesson
      @decision = decision
      @payment = payment
      @payer = payment.payer_first_name
    end

    def lines(coach_connected:, student_connected:)
      [ money_line, penalty_line,
        Copy.calendar_line(coach_connected: coach_connected, students: student_connected ? [ @payer ] : []) ].compact
    end

    private

    def money_line
      return not_charged_line unless @decision.charged

      case @decision.reason
      when "weather" then weather_line
      when "student"
        # Charged only inside the window; before it the cancellation is free (not_charged_line).
        if waivable?
          "#{charge_clause}: the lesson is inside your #{@lesson.cancellation_window_name}. "             "You can waive some or all of it afterwards."
        else
          "#{charge_clause}."
        end
      else
        "#{charge_clause}."
      end
    end

    # What the charge uses: "Priya is charged S$80", "Lisa's 1 h of credit for the lesson is used",
    # "Priya's 1 h of credit for the lesson is used and the card is charged S$40", or, when it comes to S$0,
    # "Priya isn't charged" (the rules may still give credit back, which the caller adds). The card's
    # amount is what a cancellation takes: the distance charge is in it only when the coach still
    # charges it with no trip (Lessons::Payment#no_trip_card_cents).
    def charge_clause
      credits = "#{@payer}'s #{Copy.credits(@payment.credit_minutes)} for the lesson is used" if @payment.credit_minutes.positive?
      card = Copy.money(@payment.no_trip_card_cents) if @payment.no_trip_card_cents.positive?
      if credits && card then "#{credits} and the card is charged #{card}"
      elsif credits then credits
      elsif card then "#{@payer} is charged #{card}"
      else "#{@payer} isn't charged"
      end
    end

    # A weather cancellation spends what was reserved, so the coach is paid, then gives the lesson's
    # length back as new credit. With credit in it, the line says the credit pays (it is only reserved
    # until then) and, when the same hours come back, that the payer's credit doesn't change
    # (Joshua, 11 Dec 2026: "is used" read as if the credit had already gone).
    def weather_line
      back = Copy.credits(@decision.credit_back_minutes)
      return "#{charge_clause} and gets #{back} to book with you again." if @payment.credit_minutes.zero?

      credits = "#{@payer}'s #{Copy.credits(@payment.credit_minutes)}"
      card = @payment.no_trip_card_cents
      paid = card.zero? ? "#{credits} pays for the lesson" : "#{credits} and #{Copy.money(card)} from the card pay for the lesson"
      same = (", so #{@payer}'s credit doesn't change" if card.zero? && @decision.credit_back_minutes == @payment.credit_minutes)
      "#{paid}, so you're paid for it. #{@payer} gets #{back} back to book with you again#{same}."
    end

    # Whether a waiver could still give something back (Waivers.max_minutes, as Waivable uses).
    def waivable?
      Waivers.max_minutes(lesson_minutes: @lesson.duration_minutes, credit_back_minutes: @decision.credit_back_minutes).positive?
    end

    # "Priya isn't charged." then what happens to the card and to the reserved credits.
    def not_charged_line
      parts = [ "#{@payer} isn't charged." ]
      if @payment.card_cents.positive?
        parts << (@payment.hold_placed? ? "The #{Copy.money(@payment.card_cents)} hold on the card is released." : "Nothing is taken from the card.")
      end
      if @payment.credit_minutes.positive?
        parts << "#{Copy.credits(@payment.credit_minutes)} goes back to #{@payer}'s credits."
      end
      parts.join(" ")
    end

    def penalty_line
      if @decision.penalty_reason
        "You get 1 penalty point, because the lesson is less than 24 hours away."
      elsif @decision.reason == "weather" && @decision.within_24_hours
        "No penalty point: weather cancellations don't count."
      end
    end
  end
end
