module Coach
  # The lesson details screen's sentences (Lesson-details, Late-cancel-waive and Reschedule-sent
  # boards, and "Undrawn copy" in the slice 2 plan). Formats come from Copy; the app shows the lines
  # as given.
  module LessonDetailLines
    # What ended a booking nobody had agreed to, by its Cancellation reason: on the lesson, and in the student's history.
    NEVER_AGREED = {
      "no_answer_from_coach" => "You didn't answer in time", "no_answer_from_student" => "Nobody accepted this lesson before it ended",
      "another_booking_accepted" => "Another booking took this time", "request_withdrawn" => "The request was taken back"
    }.freeze
    EARNINGS_UNCHANGED = "Your earnings for this lesson don't change.".freeze

    # The lesson's own title, or "Tennis lesson".
    def self.title(lesson)
      lesson.title.presence || "#{lesson.sport.name} #{lesson.for_class? ? 'group class' : 'lesson'}"
    end

    # For another time for a skipped week: "Instead of Chloe's Sat 26 Dec lesson, which was skipped."; nil for any other.
    def self.make_up(lesson)
      return unless lesson.make_up?

      "Instead of #{Copy.first_name(lesson.learner.name)}'s #{Copy.day(SkippedWeeks.made_up_starts_at(lesson))} lesson, which was skipped."
    end

    # How the lesson is paid, by its state. A code that takes the whole price is "Nothing to pay", so the row is
    # there with the code (promo_note); a lesson with no price has no line (nil).
    # - open:        "1 h of Lisa's credit reserved", "S$80 on James's card",
    #                "1 h of credit reserved, S$40 on Ravi's card"
    # - charged:     "1 credit used, 9 left", "S$80 charged to James's card",
    #                "1 credit used, 0 left, S$40 charged to Ravi's card"
    # - not_charged: "1 credit refunded, 10 left", "Nothing charged to Priya's card",
    #                "1 credit refunded, 1 left, nothing charged to the card"; of credit that had expired
    #                by the day it came free, only back_minutes are back (Credits.back_minutes): "0.5 credits refunded,
    #                3 left, the other 30 min has expired", "Lisa's 1 h of credit has expired". What the payer's bank took
    #                as it came free (bank_minutes) says so: "Lisa's 1 h of credit didn't come back, because the bank took
    #                back the payment for it"
    # given_minutes: credit given back for the lesson (weather, the coach, HiCoach), said last with what is left then:
    # "1 credit used, 0.5 credits refunded, 9.5 left". left: lesson.credit_left_minutes (Credits::Said).
    # back_minutes: nil when the lesson used its credit. With :charged it didn't go ahead, and the money, taken before it,
    # came back as credit too (Payments::TakenEarly): "S$40 charged to Ravi's card, 1 credit refunded, 1 left".
    # earlier: Payments::TakenEarly.earlier_line, said last.
    # While payments are on, the card's part says what has really happened (LessonCardMoney), with
    # seven more states, and card_cents is the amount really held, charged or owed:
    # - to_pay:      "S$80 to pay", "1 h of credit reserved, S$40 to pay": there is no saved card to name, and the note says
    #                what happens without one
    # - held:        "S$80 held on James's card", "1 h of credit reserved, S$40 held on Ravi's card"
    #                (the hold's own amount: more than the card's part when credit came after it,
    #                and the note then says what is taken: payment_note, :held_more)
    # - taken:       "1 h of credit reserved, S$80 charged to Ravi's card": taken before the lesson
    # - taken_waiting: "1 h of credit once Ravi accepts, S$80 charged to Ravi's card": taken before he accepts
    # - charging:    the same after the lesson: "1 credit used, S$40 held on Ravi's card"
    # - unpaid:      "S$80 not paid yet", "1 credit used, 0 left, S$40 not paid yet"
    # - checking:    "HiCoach is still checking the payment", in place of "Nothing charged": cancelled for its payment, and
    #                it isn't known yet whether the money was taken (CardPayment.still_checking?)
    # and two for an unpaid lesson staff marked as paid outside the app:
    # - paid_to_hicoach: "S$80 paid to HiCoach"
    # - paid_to_you:     "S$80 paid to you directly"
    def self.payment(payment, state:, card_cents: nil, back_minutes: nil, bank_minutes: 0, given_minutes: 0, left: nil, earlier: nil)
      payer = payment.payer_first_name
      given_minutes += back_minutes if back_minutes && state == :charged
      given = (Credits::Said.refunded(given_minutes, left: left) if given_minutes.positive?)
      used = Credits::Said.used(payment.credit_minutes, left: (left unless given)) if payment.credit_minutes.positive? && !back_minutes
      credits = Copy.credits(payment.credit_minutes) if payment.credit_minutes.positive?
      card = Copy.money(card_cents || payment.card_cents) if payment.card_cents.positive?
      return ("Nothing to pay" if payment.promo_off_cents.positive?) unless credits || card

      case state
      when :waiting then [ ("#{credits} once #{payer} accepts" if credits), ("#{card} on #{payer}'s card" if card) ].compact.join(", ")
      when :open then reserved_line(credits, "#{card} on #{payer}'s card", card, payer, payment.credit_minutes)
      when :to_pay then reserved_line(credits, "#{card} to pay", card, payer, payment.credit_minutes)
      when :held then reserved_line(credits, "#{card} held on #{payer}'s card", card, payer, payment.credit_minutes)
      when :taken then paid_line(reserved_line(credits, "#{card} charged to #{payer}'s card", card, payer, payment.credit_minutes), nil, given, earlier)
      when :taken_waiting then paid_line(("#{credits} once #{payer} accepts" if credits), "#{card} charged to #{payer}'s card", given, earlier)
      when :charging then paid_line(used, ("#{card} held on #{payer}'s card" if card), given)
      when :unpaid then paid_line(used, ("#{card} not paid yet" if card), given)
      when :paid_to_hicoach then paid_line(used, ("#{card} paid to HiCoach" if card), given)
      when :paid_to_you then paid_line(used, ("#{card} paid to you directly" if card), given)
      when :charged then paid_line(used, ("#{card} charged to #{payer}'s card" if card), given, earlier)
      when :not_charged
        if used then paid_line(used, ("nothing charged to the card" if card), given)
        elsif credits
          [ *back_parts(payment.credit_minutes, back_minutes, bank_minutes, payer, left), ("nothing charged to the card" if card) ].compact.join(", ")
        else "Nothing charged to #{payer}'s card"
        end
      when :checking
        [ *(back_parts(payment.credit_minutes, back_minutes, bank_minutes, payer, left) if credits), CardPayment::STILL_CHECKING.delete_suffix(".") ].join(", ")
      else raise ArgumentError, "unknown payment state #{state.inspect}"
      end
    end

    def self.back_parts(credit_minutes, back_minutes, bank_minutes, payer, left)
      parts = back_minutes.zero? ? [] : [ Credits::Said.refunded(back_minutes, left: left) ]
      [ [ credit_minutes - back_minutes - bank_minutes, "has expired" ],
        [ bank_minutes, "didn't come back, because the bank took back the payment for it" ] ].each do |minutes, what|
        parts << "#{parts.empty? ? "#{payer}'s #{Copy.credits(minutes)}" : "the other #{Copy.duration(minutes)}"} #{what}" if minutes.positive?
      end
      parts
    end
    private_class_method :back_parts

    # The lesson's distance charge, for its own row on the lesson screen; nil when it has none, or when the lesson
    # was cancelled and the charge isn't taken.
    # line: "S$30 · 5 km or more from where your trips start"; note: what happens to it when no
    # trip is made, while that can still happen. The payment line's card amount includes it.
    def self.surcharge(lesson)
      return unless lesson.surcharge_cents.positive?
      return if lesson.status == "cancelled" && !(lesson.cancellation&.charged? && lesson.surcharge_when_no_trip)

      { cents: lesson.surcharge_cents,
        line: "#{Copy.money(lesson.surcharge_cents)} · #{Copy.surcharge_band(lesson.surcharge_km, 'your')}",
        note: (Copy.surcharge_no_trip_line(lesson, late: "the student cancels late") unless %w[completed cancelled].include?(lesson.status)) }
    end

    def self.paid_line(used, card_part, given, earlier = nil) = [ used, card_part, given, earlier ].compact.join(", ")
    private_class_method :paid_line

    def self.reserved_line(credits, card_part, card, payer, minutes)
      if credits && card then "#{credits} reserved, #{card_part}"
      elsif credits then "#{Copy.duration(minutes)} of #{payer}'s credit reserved"
      else card_part
      end
    end
    private_class_method :reserved_line

    # For a lesson that isn't cancelled for its card (Payments::CardGrace.paid_at_once).
    GOES_AHEAD = "The lesson goes ahead, and you're paid once the money arrives.".freeze

    # The sentence under the payment line while payments are on, when there is more to say than the
    # line does (LessonCardMoney's note). at: the day the hold is placed, or the time it must be
    # placed by. cents: the amount a dispute or a refund is about.
    # "Lisa used your code SUMMER10: S$40 off." so the coach sees why the card's part is less than the price.
    # With one of HiCoach's codes it also says what HiCoach paid for it (the wallet's own row, rule 16), or
    # what HiCoach pays while the lesson is still to come. A lesson that brought nothing says neither.
    def self.promo_note(payment)
      off = payment.promo_off_in_all_cents
      return unless off.positive?

      code = payment.promo_code
      used = "#{payment.payer_first_name} used #{code.hicoach? ? "HiCoach's" : 'your'} code #{code.code}: #{Copy.money(off)} off."
      return used unless code.hicoach?

      paid = ::PromoCodes::HicoachPays.paid_cents(payment.lesson)
      if paid.positive? then "#{used} HiCoach paid you #{Copy.money(paid)} for it."
      elsif Payments.on? && LessonMoney::STATUSES.include?(payment.lesson.status)
        "#{used} HiCoach pays you #{Copy.money(payment.hicoach_pays_cents)} for it, so you earn what the full price brings."
      else used
      end
    end

    # "You earned S$76.12 after HiCoach's S$3.88 fee."
    def self.earned(cents, fee_cents) = "You earned #{Copy.money(cents)} after HiCoach's #{Copy.money(fee_cents)} fee."

    # hicoach_pays: HiCoach gave the money back itself (Disagreements::LateGiveBack), so none of it came off the wallet.
    def self.payment_note(kind, payer:, at: nil, cents: nil, hicoach_pays: false)
      case kind
      when nil then nil
      when :hold_later then "The card is held from #{Copy.day(at)}, 6 days before the lesson."
      when :held_more then "#{Copy.money(cents)} of it is charged when the lesson ends. The rest goes back to #{payer}'s card."
      when :not_held_yet
        "The card isn't held yet. HiCoach keeps trying, and if it still isn't held by #{Copy.day_time(at)}, the lesson is cancelled."
      when :declined_for_now
        "#{payer}'s card was declined. HiCoach asks #{payer} for another every day. If there is no working card by #{Copy.day_time(at)}, the lesson is cancelled."
      when :no_card_yet then "#{payer} has no card saved yet. Without one by #{Copy.day_time(at)}, the lesson is cancelled."
      when :needs_approval
        "#{payer}'s bank wants #{payer} to approve the payment. If it isn't approved by #{Copy.day_time(at)}, the lesson is cancelled."
      when :goes_ahead_no_card then "#{payer} has no card saved yet. #{GOES_AHEAD}"
      when :goes_ahead_declined then "#{payer}'s card was declined. #{GOES_AHEAD}"
      when :goes_ahead_approval then "#{payer}'s bank wants #{payer} to approve the payment. #{GOES_AHEAD}"
      when :goes_ahead_unheld then "The card isn't held yet. HiCoach keeps trying. #{GOES_AHEAD}"
      when :hold_lost then "#{payer}'s card can't be held for this lesson any more."
      when :bank_not_reached then "HiCoach can't reach the bank to hold it, and keeps trying. Nothing is wrong with #{payer}'s card."
      when :bank_still_tried
        "HiCoach can't reach the bank to hold it, and keeps trying. If it still isn't held by #{Copy.day_time(at)}, you choose whether to teach the lesson."
      when :teaching_unheld
        "#{payer}'s card isn't held. It's tried again when the lesson ends, and you're paid once the money arrives."
      when :charging then "It's charged within a few minutes."
      when :charging_part then "#{Copy.money(cents)} of it is charged within a few minutes. The rest goes back to #{payer}'s card."
      when :unpaid_declined
        "#{payer}'s card was declined when the lesson ended. #{payer} can't book again until it's paid, and you're paid once the money arrives."
      when :unpaid_declined_cancelled
        "#{payer}'s card was declined after the lesson was cancelled. #{payer} can't book again until it's paid, and you're paid once the money arrives."
      when :unpaid_approval
        "#{payer}'s bank wanted #{payer} to approve the payment. #{payer} can't book again until it's paid, and you're paid once the money arrives."
      when :unpaid_no_card
        "#{payer} had no card to charge. #{payer} can't book again until it's paid, and you're paid once the money arrives."
      when :unpaid_rest
        "#{payer} paid for part of the lesson before it was made longer. #{payer} can't book again until the rest is paid, and you're paid for it once the money arrives."
      when :unpaid_covered then "#{payer} hasn't paid for this lesson yet. HiCoach has paid you for it."
      when :hold_failed then "The lesson was cancelled because #{payer}'s payment couldn't be held."
      when :out_of_reach
        "The lesson was cancelled because HiCoach couldn't reach the bank to hold the payment. Nothing is wrong with #{payer}'s card."
      when :not_approved then "The lesson was cancelled because the payment wasn't approved in time."
      when :approval_shut then "The lesson was cancelled because the payment couldn't be approved while HiCoach was closed."
      when :hold_no_card then "The lesson was cancelled because #{payer} had no saved card."
      when :no_card then "#{payer} hasn't saved a card with HiCoach, so HiCoach won't take this payment."
      when :taken_early then "It was taken before the lesson, and pays for it."
      when :taken_early_back then "It was taken before the lesson, so it came back to #{payer} as credit with you."
      when :taken_early_over then "#{payment_note(:taken_early, payer: payer)} HiCoach settles the #{Copy.money(cents)} with #{payer}."
      when :taken_over then "HiCoach settles the other #{Copy.money(cents)} with #{payer}."
      when :taken_early_part_back then "#{payment_note(:taken_early_part_back_settled, payer: payer, cents: cents)} HiCoach settles the #{Copy.money(cents)} with #{payer}."
      when :taken_early_part_back_settled then "It was taken before the lesson. All but #{Copy.money(cents)} came back to #{payer} as credit with you."
      when :taken_early_rest_to_card then "#{payment_note(:taken_early_part_back_settled, payer: payer, cents: cents)} The #{Copy.money(cents)} goes back to #{payer}'s card."
      when :taken_early_not_back
        "It was taken before the lesson. It didn't come back to #{payer} as credit. HiCoach settles the #{Copy.money(cents)} with #{payer}."
      when :taken_early_not_back_settled
        "It was taken before the lesson. It didn't come back to #{payer} as credit. HiCoach has settled the #{Copy.money(cents)} with #{payer}."
      when :taken_early_to_card then "It was taken before the lesson. It goes back to #{payer}'s card."
      when :going_back then "#{Copy.money(cents)} is going back to #{payer}'s card."
      when :went_back then "#{Copy.money(cents)} went back to #{payer}'s card."
      when :not_back then "#{Copy.money(cents)} couldn't be sent back to #{payer}'s card.#{" It stays off your wallet, for #{payer}." unless hicoach_pays}"
      when :back_waits_for_bank
        "#{payer}'s bank is asking about this payment. #{Copy.money(cents)} goes back to #{payer}'s card once the bank has finished." \
          "#{" It is off your wallet already, for #{payer}." unless hicoach_pays}"
      when :not_back_by_hand then "#{Copy.money(cents)} isn't sent to #{payer}'s card #{CardRefund::FOR_NOW}.#{" It stays off your wallet, for #{payer}." unless hicoach_pays}"
      when :settled_by_hand then "HiCoach settled #{Copy.money(cents)} for #{payer} another way.#{' It stays off your wallet.' unless hicoach_pays}"
      when :dispute_asked then "#{payer}'s bank is asking about this payment. HiCoach is answering, and nothing has come off your wallet for it."
      when :dispute_taken
        "#{payer} disputed this payment and the bank took it back. #{Copy.money(cents)} is off your wallet, and goes back if the dispute is won."
      when :dispute_lost then "#{payer} disputed this payment and the bank took it back. #{Copy.money(cents)} is off your wallet."
      when :dispute_no_more then "#{payer} disputed this payment and the bank took it back. Nothing more comes off your wallet."
      when :dispute_refunded then "#{payer} disputed this payment, so HiCoach gave money back. #{Copy.money(cents)} is off your wallet."
      when :dispute_refunded_no_more then "#{payer} disputed this payment, so HiCoach gave money back. Nothing more comes off your wallet."
      when :dispute_won_refunded
        "The dispute is won. #{Copy.money(cents)} stays off your wallet, because #{payer} already has it back from HiCoach."
      when :dispute_returned then "#{payer} disputed this payment and the bank gave it back. #{Copy.money(cents)} is back in your wallet."
      when :dispute_covered then "#{payer}'s bank took this payment back, but #{Copy.money(cents)} of it comes from HiCoach and not from you. That is back in your wallet."
      else raise ArgumentError, "unknown payment note #{kind.inspect}"
      end
    end

    # "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec." A series with an end
    # date: "... every Sat at 11:00 am until Sat 27 Feb. This one is Sat 12 Dec." The day and time are the
    # pattern's in this lesson's week, so a weekly lesson moved for good says where it is now.
    def self.repeats(lesson, series)
      pattern = RescheduleLines.pattern_start(lesson)
      last = series.ends_on && Series::Occurrences.new(series).pattern_start(series.ends_on.in_time_zone + series.start_minute.minutes)
      Copy.sentences("#{Copy.first_name(lesson.learner.name)}'s lesson repeats every #{Copy.weekday_short(pattern.to_date.cwday)} " \
                     "at #{Copy.time(pattern)}#{" until #{Copy.day(last)}" if last}. " \
                     "This one is #{Copy.day(lesson.starts_at)}.")
    end

    # What a reschedule request covers: one series lesson ("This lesson only.", "The weekly lesson stays on
    # Saturdays.", the day the week's pattern has, during a period the period's), a period ("These
    # weeks: Sat 12 Dec – Sat 2 Jan.", the days of the pattern, which moving one lesson doesn't change) or
    # this and all future lessons, then the weeks it skips. Last, while it waits for the
    # coach, what the student wrote with it; that is all a one-off lesson has.
    # While the coach's request waits for the student, the rest of the Reschedule-sent wording: what
    # stands until the student answers, and what happens either way (waiting_for_student).
    def self.reschedule(request, lesson, payment:, waiting_for_student:)
      pattern = RescheduleLines.pattern_start(lesson)
      lines =
        case request.scope
        when "until" then [ "These weeks: #{Copy.day(pattern)} – #{Copy.day(RescheduleLines.week_start(lesson, request.until_on))}." ]
        when "all_later" then [ RescheduleLines::ALL_LATER ]
        else pattern ? [ "This lesson only.", "The weekly lesson stays on #{Copy.weekday_plural(pattern.to_date.cwday)}." ] : []
        end
      lines = [ *lines, skipped(request), note(request) ].compact
      lines << offered_line(request, payment) if waiting_for_student && request.several_times?
      lines.concat(waiting_lines(request, lesson, pattern, payment)) if waiting_for_student
      lines
    end

    # The weeks a change leaves out: "Skipped: Sat 26 Dec, Sat 2 Jan."; nil for none.
    def self.skipped(request)
      weeks = request.reschedule_request_weeks.select { _1.choice == "skip" }.map { RescheduleLines.changed_week(request, _1) }.sort
      "Skipped: #{weeks.map { Copy.day(_1) }.join(', ')}." if weeks.any?
    end

    # "Lisa's note: Football on Saturdays", whoever of the family asked, as on the Requests list; nil once answered.
    def self.note(request)
      text = request.student_note_for_coach.presence if request.status == "waiting"
      "#{Copy.first_name(request.requested_by.name).upcase_first}'s note: #{text}" if text
    end
    private_class_method :note

    # "Lisa picks one of the 3 times you offered." (the times themselves are in reschedule.times)
    def self.offered_line(request, payment)
      Copy.sentences("#{payment.payer_first_name} picks one of the #{request.times.size} times you offered.")
    end
    private_class_method :offered_line

    # "Sat 12 Dec, 11:00 am stands until Lisa answers." (a series change: "Chloe's lessons stay on
    # Saturdays at 11:00 am until Lisa answers."), then "If Lisa declines or doesn't answer in time, the
    # lesson goes ahead as booked. If Lisa accepts, the reserved credit moves with it." (a card lesson:
    # "…the card hold moves with it."; both: "…the reserved credit and the card hold move with it."). A card
    # that isn't held yet, more than 6 days before the lesson, has no hold to speak of.
    def self.waiting_lines(request, lesson, pattern, payment)
      payer = payment.payer_first_name
      stands =
        if request.scope == "this_lesson" then "#{Copy.day_time(lesson.starts_at)} stands until #{payer} answers."
        else
          "#{Copy.first_name(lesson.learner.name).upcase_first}'s lessons stay on #{Copy.weekday_plural(pattern.to_date.cwday)} " \
            "at #{Copy.time(pattern)} until #{payer} answers."
        end
      card = Payments::TakenEarly.payment(lesson) ? "card payment" : "card hold"
      moves =
        if payment.credit_minutes.positive? && payment.hold_placed? then "the reserved credit and the #{card} move with it"
        elsif payment.credit_minutes.positive? then "the reserved credit moves with it"
        elsif payment.hold_placed? then "the #{card} moves with it"
        end
      either = "If #{payer} declines or doesn't answer in time, the lesson goes ahead as booked."
      [ stands, moves ? "#{either} If #{payer} accepts, #{moves}." : either ].map { Copy.sentences(_1) }
    end
    private_class_method :waiting_lines

    # "of 1 h", under the waiver stepper.
    def self.waiver_of(max_minutes)
      "of #{Copy.duration(max_minutes)}"
    end

    # "Alex's lessons already use 45 min of it, so you can't give back less."
    def self.waiver_taken(minutes, payer:)
      Copy.sentences("#{payer}'s lessons already use #{Copy.duration(minutes)} of it, so you can't give back less.")
    end

    # Before the coach gives anything: the payer's account is shut. Nil while it is open.
    def self.waiver_to_shut(user, payer:)
      return unless Identity::Access.refused?(user)

      then_what = " until the account is on again" unless Identity::Access.closed?(user)
      "#{payer}'s account is #{Identity::Access.shut_how(user)}, so credit you give back here can't be booked with#{then_what}."
    end

    def self.waiver_with_the_bank(payer:, refunded: false)
      return "HiCoach refunded #{payer}'s payment for this lesson, so you can't change the credit you gave back." if refunded

      "#{payer}'s bank took back the payment for this lesson. While the bank has it, you can't change the credit you gave back."
    end

    # "Waived Sat 12 Dec: 1 credit refunded to James." (the date of the latest change).
    def self.waived(waived_at, minutes, payer:)
      "Waived #{Copy.day(waived_at)}: #{Credits::Said.refunded(minutes)} to #{payer}."
    end

    # "Given back Sat 12 Dec: 0.5 credits refunded to Marcus." for a lesson that was taught (the date of
    # the latest change).
    def self.given_back(given_at, minutes, payer:)
      "Given back #{Copy.day(given_at)}: #{Credits::Said.refunded(minutes)} to #{payer}."
    end

    # "Weather stopped play at 9:20 am: 30 min played. 0.5 credits refunded to Marcus." A free lesson
    # gives no credit back, so its line stops after what was played. One that isn't paid gives it later
    # (Credits::AfterPayment): "Marcus gets 0.5 credits once the lesson is paid."
    def self.weather(report, payer:)
      line = "Weather stopped play at #{Copy.time(report.stopped_at)}#{Weather.played_words(report.played_minutes, report.unplayed_minutes)}"
      back = report.rules_credit_back_minutes
      waiting = Credits::AfterPayment.waiting_minutes(report.lesson, now: Time.current)
      [ line, ("#{Credits::Said.refunded(back - waiting)} to #{payer}." if back > waiting),
        ("#{payer} gets #{Credits::Said.to_come(waiting)}#{' more' if back > waiting}#{Credits::AfterPayment.once_paid(report.lesson, now: Time.current)}." if waiting.positive?) ].compact.join(" ")
    end

    # A student's weather report waiting for the coach (spec, 10 Dec 2026): what agreeing does, and
    # until when the coach can answer. "Lisa reported that weather stopped play at 10:20 am: 30 min
    # played. If you agree, Lisa gets 30 min of credit back. Your earnings for this lesson don't change."
    # Before the start: "Lisa asks you to cancel for the weather. If you agree, the lesson is cancelled and Lisa gets 1 h of credit
    # back, as when you cancel for weather." Agreed to once it has started, the lesson isn't cancelled: none of it
    # counts as played (Weather::AnswerStudentReport).
    def self.student_weather(report, payer:, now:)
      lesson = report.lesson
      who = Copy.first_name(report.reported_by.name)
      free = Cancellations::Rules.free?(lesson)
      if report.before_start? && now >= lesson.starts_at
        line = "#{who} asked before the lesson to cancel it for the weather. If you agree, none of it counts as played"
        free ? "#{line}." : "#{line}, and #{payer} gets #{Copy.credits(lesson.duration_minutes)} back. #{EARNINGS_UNCHANGED}"
      elsif report.before_start?
        back = free ? "" : " and #{payer} gets #{Copy.credits(lesson.duration_minutes)} back, as when you cancel for weather"
        "#{who} asks you to cancel for the weather. If you agree, the lesson is cancelled#{back}."
      else
        played = Weather.played_minutes(lesson, stopped_at: report.stopped_at, step_minutes: Weather.step_minutes_for(lesson))
        back = free ? 0 : lesson.duration_minutes - played
        line = "#{who} reported that weather stopped play at #{Copy.time(report.stopped_at)}" \
               "#{Weather.played_words(played, lesson.duration_minutes - played)}"
        back.positive? ? "#{line} If you agree, #{payer} gets #{Copy.credits(back)} back. #{EARNINGS_UNCHANGED}" : line
      end
    end

    # "Answer by 12:00 pm. If you don't, it is accepted.", or "Answer by Fri 25 Dec, 12:30 am. ..."
    def self.student_weather_answer_by(report)
      "Answer by #{Copy.until_time(report.answer_by, asked_at: report.reported_at)}. If you don't, it is accepted."
    end

    # "Lisa reported at 11:12 am that you didn't show up. If you agree, the lesson is cancelled and
    # Lisa isn't charged. You get no penalty point."
    def self.no_show(report, payer:)
      charge = if report.lesson.paid_in_old_app then " and HiCoach gives #{payer} back what was paid for it in the old app"
      elsif !Cancellations::Rules.free?(report.lesson) then " and #{payer} isn't charged"
      end
      "#{Copy.first_name(report.reported_by.name)} reported at #{Copy.time(report.reported_at)} that you didn't show up. " \
        "If you agree, the lesson is cancelled#{charge}. You get no penalty point."
    end

    # "Answer by midnight. If you don't, the lesson is cancelled and you aren't paid."
    def self.no_show_answer_by(report)
      "Answer by #{report.answer_by_words}. If you don't, the lesson is cancelled#{no_show_unpaid(report.lesson, on: report.answer_by)}."
    end

    # Nothing for a lesson that costs nothing, one paid for in the old app, or one whose credit pays the coach anyway.
    # on: when the lesson is cancelled.
    def self.no_show_unpaid(lesson, on:)
      " and you aren't paid" unless Cancellations::Rules.free?(lesson) || lesson.paid_in_old_app || Credits.expired_pays_coach?(lesson, on: on)
    end

    # "Chloe didn't show up. You recorded it on Sat 12 Dec, 11:20 am."
    def self.student_no_show(lesson)
      Copy.sentences("#{Copy.first_name(lesson.learner.name)} didn't show up. You recorded it on #{Copy.day_time(lesson.student_no_show_at)}.")
    end

    # Who knows of it, and that the money stays as it was (spec, "A student who does not turn up is
    # charged in full").
    def self.student_no_show_note(payer:)
      Copy.sentences("#{payer} isn't told, and the payment doesn't change. HiCoach can see it if the lesson is disputed.")
    end

    # A lesson whose hold was lost close to it (LostHold): what each answer does. "Lisa's card can't be
    # held for this lesson any more (S$80). If you teach it, the card is tried again at the end, and
    # you're paid once the money arrives. If you call it off, Lisa isn't charged and you get no
    # penalty point."
    def self.lost_hold(payment)
      payer = payment.payer_first_name
      money = Copy.money(payment.card_cents)
      what = if payment.lesson.lost_hold&.out_of_reach?
        "HiCoach can't reach the bank to hold #{payer}'s payment for this lesson (#{money}). Nothing is wrong with #{payer}'s card."
      else
        "#{payer}'s card can't be held for this lesson any more (#{money})."
      end
      Copy.sentences("#{what} If you teach it, the card " \
        "is tried again at the end, and you're paid once the money arrives. If you call it off, #{payer} isn't charged and " \
        "you get no penalty point.")
    end

    # "Answer by Sat 12 Dec, 11:00 am. If you don't, the lesson stays on."
    def self.lost_hold_answer_by(lesson)
      "Answer by #{Copy.day_time(lesson.starts_at)}. If you don't, the lesson stays on."
    end

    # One amount of the waiver stepper: its label, the primary button and what it means. The whole
    # lesson of a cancellation the student asked for is worded as the Late-cancel-waive board; the
    # amount that gives back the whole lesson with the weather credit says so.
    # Once an amount is given the stepper changes it: that amount has no button, the others "Change to".
    def self.waiver_option(minutes, payer:, current_minutes: nil, floor: nil, shut: nil, whole_late_cancellation: false, whole_weather: false)
      label = Copy.duration(minutes)
      change = current_minutes ? { button: (minutes == current_minutes ? nil : "Change to #{label}") } : {}
      option = waiver_option_lines(minutes, label, payer: payer, whole_late_cancellation: whole_late_cancellation, whole_weather: whole_weather)
      option.merge(change).merge(lines: option[:lines] + [ shut, floor ].compact)
    end

    def self.waiver_option_lines(minutes, label, payer:, whole_late_cancellation:, whole_weather:)
      if whole_late_cancellation
        { minutes: minutes, label: label, button: "Waive late cancellation",
          lines: [ "#{payer} gets this lesson back as #{Copy.credits(minutes)} with you.", EARNINGS_UNCHANGED ] }
      elsif whole_weather
        { minutes: minutes, label: label, button: "Give back #{label}",
          lines: [ "#{payer} gets the whole lesson back as credit with you.", EARNINGS_UNCHANGED ] }
      else
        { minutes: minutes, label: label, button: "Give back #{label}",
          lines: [ "#{payer} gets #{Copy.credits(minutes)} back with you.", EARNINGS_UNCHANGED ] }
      end
    end
    private_class_method :waiver_option_lines
  end
end
