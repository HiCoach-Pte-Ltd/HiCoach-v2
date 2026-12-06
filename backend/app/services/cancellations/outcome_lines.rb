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
      when "weather"
        "#{@payer} is charged #{charged_amount} and gets #{Copy.credit_hours(@decision.credit_back_minutes)} to book with you again."
      when "student"
        if @decision.inside_window
          "#{@payer} is charged #{charged_amount}: the lesson is inside your #{@lesson.cancellation_window_hours}-hour " \
            "cancellation window. You can waive some or all of it afterwards."
        else
          "#{@payer} is charged #{charged_amount} and gets the lesson back as #{Copy.credit_hours(@decision.credit_back_minutes)} with you."
        end
      else
        "#{@payer} is charged #{charged_amount}."
      end
    end

    # "Priya isn't charged." then what happens to the card and to the reserved credits.
    def not_charged_line
      parts = [ "#{@payer} isn't charged." ]
      if @payment.card_cents.positive?
        parts << (@payment.hold_placed? ? "The #{Copy.money(@payment.card_cents)} hold on the card is released." : "Nothing is taken from the card.")
      end
      parts << "#{Copy.credits(@payment.credit_minutes)} goes back to #{@payer}'s credits." if @payment.credit_minutes.positive?
      parts.join(" ")
    end

    # "S$80", "1 credit", or "1 credit and S$30".
    def charged_amount
      [ (Copy.credits(@payment.credit_minutes) if @payment.credit_minutes.positive?),
        (Copy.money(@payment.card_cents) if @payment.card_cents.positive?) ].compact.join(" and ")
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
