module Student
  # One lesson's page for the person who pays for it, or another parent of the child it is for
  # (Family), hicoach.app/home/lessons/<id> (spec, "Student side, 8 Dec 2026"): the booking details
  # the lesson link page shows once confirmed. Every sentence is written here; the view shows it as
  # given.
  class LessonPage
    MOVE_LABEL = "Move lesson".freeze
    CANCEL_LABEL = "Cancel lesson".freeze
    TAKE_BACK_LABEL = "Take back request".freeze
    WEATHER_LABEL = "Report weather".freeze
    # The app's button; hicoach.app's lesson view writes the same words out itself.
    NO_SHOW_LABEL = "My coach didn't show up".freeze
    # The first of the lesson's buttons, as the app's lesson screen has it; the coach's first name follows
    # for screen readers. The buttons together are "Change this lesson".
    MESSAGE_LABEL = "Message".freeze
    ACTIONS_LABEL = "Change this lesson".freeze
    # The button under a payment alert: approving with the bank, or fixing a hold lost close to the lesson.
    APPROVE_LABEL = "Approve the payment".freeze
    FIX_LABEL = "Fix the payment".freeze
    # What the home says once a booking or weekly request is taken back; and the app, over the booking's own page,
    # which says itself that nothing is charged.
    TAKEN_BACK_NOTICE = "You took your request back. Nothing is charged.".freeze
    TAKEN_BACK_HERE = "Your request is taken back.".freeze
    # A booking or lesson link whose time went to another booking first.
    # By another booking, or a class the coach made then.
    TAKEN_LINE = "This time was taken first. Nothing is charged.".freeze

    attr_reader :lesson

    # The lesson, if this login pays for it or is a parent of the child it is for; else nil.
    def self.find(user, id)
      Family.lessons(user).includes(:sport, :learner, :recurring_series, :cancellation, coach_profile: :user).find_by(id: id)
    end

    # named: what a cancelled lesson's line calls the lesson in place of "this lesson on <the day it was
    # cancelled>", for a push that comes with no lesson on screen ("Chloe's lesson on Sat 19 Dec, 9:00 am").
    def initialize(lesson, user, now:, named: nil)
      @lesson = lesson
      @user = user
      @now = now
      @named = named
    end

    def coach = @lesson.coach_profile
    def coach_name = coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = coach.photo_link
    def chat_path = Chat::StudentChat.path(coach, @user)
    def coach_page_path = BookingPage.open_path(coach)
    def coach_page_label = BookingPage.link_label(coach)

    def title = "#{Coach::LessonDetailLines.title(@lesson)} with #{coach_name}"

    # The top of the page, as the app's lesson screen has it (App::LessonScreen): the day and time as the
    # heading ("Today, 11:00 am", "Sat 19 Dec, 11:00 am", or "3 times offered"), what it is ("Tennis with
    # Daniel") and whose it is with its length ("Chloe, 1 h").
    def heading
      return "#{@lesson.times.size} times offered" if offers_several?

      "#{App::Words.day(@lesson.starts_at, @now)}, #{Copy.time(@lesson.starts_at)}"
    end

    def about = App::Words.lesson(@lesson)
    def who_line = [ App::Words.who(@lesson.learner, @user), Copy.duration(@lesson.duration_minutes) ].compact.join(", ")

    # A booking offering several times, which the coach hasn't picked from yet.
    def offers_several? = @lesson.status == "waiting_for_coach" && @lesson.several_times?

    # Where the place opens on Google Maps, or nil for a place HiCoach can't find. The link is the place's
    # name; screen readers hear MAPS_LABEL after it.
    def maps_url = Places.maps_url(@lesson)
    MAPS_LABEL = "on Google Maps".freeze

    # How status_word is shown, as the app's status chip: booked (a tick on Emerald 100), ask (amber: it
    # waits for their answer), waiting (dashed: it waits for the coach), cancelled, stopped (weather stopped
    # it), or done.
    def status_tone
      return :stopped if stopped?

      case @lesson.status
      when "confirmed" then booked? ? :booked : :done
      when "class_made" then :booked
      when "waiting_for_coach" then :waiting
      when "waiting_for_student" then :ask
      when "cancelled", "declined" then :cancelled
      else :done
      end
    end

    # The word above the title, and whether it reads as good news.
    def status_word
      return "Stopped by weather" if stopped?

      case @lesson.status
      when "confirmed" then @lesson.ends_at > @now ? "Booked" : "Ended"
      when "waiting_for_coach" then "Waiting for #{coach_first_name}"
      when "waiting_for_student" then "Waiting for #{Family.payer_for(@user, @lesson)&.then { Copy.first_name(_1.name) } || 'you'}"
      when "completed" then "Completed"
      when "cancelled" then @lesson.expired? ? "Not booked" : "Cancelled"
      when "declined" then "Not booked"
      when "class_made" then "Booked"
      end
    end

    # In the lesson history: it has ended, or was cancelled with a charge.
    def past?
      return @past if defined?(@past)

      @past = History.lists?(@lesson, now: @now)
    end

    def booked? = @lesson.status == "confirmed" && @lesson.ends_at > @now && !stopped?

    # Weather stopped play. The lesson is still charged and completed at its end like any other, and says this
    # from then on, as on the coach's lesson (spec, "Weather", how a stopped lesson shows).
    def stopped? = %w[confirmed completed].include?(@lesson.status) && !@lesson.weather_report.nil?

    # The sentence under the title, or nil. phone: AnswerLine.
    def intro(phone: true)
      case @lesson.status
      when "waiting_for_coach"
        if @lesson.several_times?
          [ answer_line, "#{coach_first_name} picks one of the times offered, or declines. A time someone else is confirmed for " \
            "first can't be picked.", held_line || by_card_line ].compact.join(" ")
        else
            [ answer_line, AnswerLine.time_taken(phone: phone), held_line || by_card_line ].compact.join(" ")
        end
      when "declined"
        Payments::TakenEarly.said(@lesson.cancellation&.reason == "another_booking_accepted" ? TAKEN_LINE : "#{coach_first_name} couldn't take this time.", @lesson, whose: whose_card)
      when "cancelled" then Payments::TakenEarly.said(cancelled_line, @lesson, whose: whose_card)
      when "confirmed" then [ booked_by_coach_line || free_to_cancel_line, *(money_lines if booked? || (stopped? && @lesson.ends_at > @now)), book_court_line ].compact.join(" ").presence
      end
    end

    # For the one who must book it, until the lesson starts: the "Court" row alone is easy to miss.
    def book_court_line
      "You book the court." if booked? && @now < @lesson.starts_at && @lesson.court_booker == "student" && other_payer.nil?
    end

    # What was already taken from the card for a booked lesson, and what is held on it or paid by it later.
    def money_lines
      whose = whose_card
      [ Payments::TakenEarly.split_line(@lesson, whose: whose), Payments::TakenEarly.paid_line(@lesson, whose: whose) || booked_held_line || by_card_line ]
    end

    # Until when a request waits: at that time it lapses (Requests::Lapse).
    def answer_line = "#{coach_first_name} has until #{Copy.day_time(@lesson.answer_by)} to answer."

    # A lesson the coach booked as confirmed (Lessons::BookConfirmed), or a week of a weekly lesson
    # booked that way, while it is still free to cancel: who booked it, how it is paid when credit pays
    # for all of it (the payment lines say what the card pays), and until when.
    def booked_by_coach_line
      free_until = @lesson.free_to_cancel_until
      return unless @lesson.free_cancel_until && booked? && @now <= free_until

      whose = @user.id == @lesson.payer_id ? "your" : "#{Copy.first_name(@lesson.payer.name)}'s"
      paid = ", paid with #{whose} credit" if @lesson.reserved_credit_minutes >= @lesson.duration_minutes
      "#{coach_first_name} booked this #{'weekly ' if @lesson.recurring_series_id}lesson#{paid}. Free to cancel until #{Copy.day_time(free_until)}."
    end

    # "Free to cancel until Fri 8 Jan, 9:00 am.", on a booked lesson until then.
    def free_to_cancel_line
      free_until = @lesson.free_to_cancel_until
      "Free to cancel until #{Copy.day_time(free_until)}." if booked? && @now <= free_until
    end

    # The coach's request to move the lesson, waiting for this login's answer; or nil.
    def request_card
      return @request_card if defined?(@request_card)

      @request_card = RequestCard.for(@lesson, @user, now: @now)
    end

    # The login's own request to move the lesson, which the coach hasn't answered; or nil.
    def own_request_card
      return @own_request_card if defined?(@own_request_card)

      @own_request_card = OwnRequestCard.for(@lesson, @user, now: @now)
    end

    # The address of the page for asking to move the lesson; nil when it can't be asked now (not
    # booked, started, a request already waiting, or a coach who takes no requests).
    def move_path
      "/home/lessons/#{@lesson.id}/move" if Reschedules::Ask.open?(@lesson, now: @now)
    end

    # For a booked lesson of a coach who set "no reschedules": why there is no "Move lesson".
    def no_moves_line
      return unless booked? && @lesson.starts_at > @now && !Reschedules::Ask.taken_by?(coach)

      Copy.no_reschedules(coach)
    end

    # The address of the page that asks before cancelling; nil when the lesson can't be cancelled
    # (not booked, or started).
    def cancel_path
      "/home/lessons/#{@lesson.id}/cancel" if Lessons::CancelByStudent.cancellable?(@lesson, now: @now)
    end

    # "Rate Daniel", or "Change your review", on a lesson that has been taught, once the login may rate
    # the coach (ReviewPage.link); else nil.
    def review_link
      return @review_link if defined?(@review_link)

      @review_link = (ReviewPage.link(@user, coach, now: @now) if Reviews::Allowed.taught?(@lesson, @now))
    end

    # The end of the coach's booking page address that suggests times near this one (BookingPage.suggested), for a
    # request the coach declined or didn't answer, or a lesson the coach cancelled (for themself, the weather or their
    # holiday); else nil. Another time for a skipped week is picked on that week's own page (skipped_week) while it can
    # be, and nothing is booked while this lesson is owed for.
    def other_times_query
      return unless came_to_nothing? || OTHER_TIMES_REASONS.include?(@lesson.cancellation&.reason)
      return if skipped_week || skipped_record || owed_line || (@lesson.make_up? && !came_to_nothing?)

      BookingPage.other_times_query(coach, @lesson.starts_at, @lesson.duration_minutes)
    end
    OTHER_TIMES_REASONS = %w[coach weather coach_holiday].freeze

    # A week of a weekly lesson that was skipped, while another time can still be picked for it (SkippedWeeks::Week,
    # whose page picks one): this lesson's own week, or the week a request that came to nothing was for; else nil.
    def skipped_week
      return @skipped_week if defined?(@skipped_week)

      @skipped_week = if skipped_record then SkippedWeeks.find(@user, skipped_record.id, now: @now)
      elsif came_to_nothing? then SkippedWeeks.instead_of(@lesson, @user, now: @now)
      end
    end

    # Where "Take back request" posts, for a booking the coach hasn't answered; else nil.
    def take_back_path
      "/home/lessons/#{@lesson.id}/take_back" if Requests::TakeBack.open?(@lesson, @user)
    end

    # Whether the buttons under these lines show: not while staff have stopped the cards (Paused), when the lines say so.
    def may_pay? = !Paused.stops_paying?(@user)
    BANK_ASKS = "Your bank wants you to approve the payment for this lesson.".freeze

    # A hold waiting for the student's bank: approve it in time or the lesson is cancelled (Payments::Approval).
    # nil with nothing to approve.
    def approve_line
      approval = Payments::Approval.new(@lesson, @user, now: @now)
      return unless approval.bank_waiting?
      return "#{BANK_ASKS} #{Payments::PageBand::CLOSED}" unless may_pay?

      by = approval.approve_by
      "#{BANK_ASKS} " +
        (by ? "#{if_it_stays}approve it by #{Copy.day_time(by)}, or the lesson is cancelled.".upcase_first : "Approve it now, so it's paid for when it ends. #{if_it_stays ? "#{if_it_stays}it" : 'The lesson'} goes ahead.")
    end

    # A lesson that is cancelled because its payer has no card, or a moved one that was declined
    # (Payments::CardGrace.needs_card_by), or one that is never cancelled for it (paid_at_once?) and has no card that can
    # pay: what to do. nil for the other parent.
    def add_card_line
      return if other_payer

      by = Payments::CardGrace.needs_card_by(@lesson, @now)
      if by
        declined = Payments::CardGrace.declined?(@lesson)
        return "#{"Your card was declined. " if declined}#{if_it_stays ? "#{if_it_stays}it" : 'This lesson'} is cancelled if there is no #{"working " if declined}card " \
               "by #{Copy.day_time(by)}. Add #{declined ? 'another' : 'your'} card in Account, Your card."
      end
      ask = Payments::CardGrace.goes_ahead_unpaid(@lesson, @now) or return

      declined = ask[:declined]
      money = Copy.money(ask[:amount_cents])
      "#{declined ? 'Your card was declined, so this' : 'This'} lesson isn't paid for yet. #{"#{if_it_stays}it goes ahead.".upcase_first} " \
        "Add #{declined ? 'another' : 'your'} card in Account, Your card, and #{money} is taken when it ends."
    end

    # A booking whose hold the bank wants to approve with the person: the line above "Approve the
    # payment", or nil. For the other parent, who can't approve Lisa's card (another time for a skipped week
    # is held on the weekly lesson's payer), it says whose bank it is and who can approve.
    def approve_booking_line
      return unless @lesson.status == "waiting_for_coach" && @lesson.card_payments.any? { _1.status == "needs_action" }

      if other_payer
        payer = Copy.first_name(other_payer.name)
        return "#{payer}'s bank wants #{payer} to approve the payment for this lesson. #{Payments::PageBand::CLOSED}" unless may_pay?

        return "#{payer}'s bank wants #{payer} to approve the payment for this lesson. Ask #{payer} to approve it now, so the " \
               "lesson can go ahead when #{coach_first_name} accepts."
      end

      return "#{BANK_ASKS} #{Payments::PageBand::CLOSED}" unless may_pay?

      "#{BANK_ASKS} Approve it now, so the lesson can go ahead when " \
        "#{coach_first_name} accepts."
    end

    # A lesson whose hold was lost close to it (LostHold): the line above "Fix the payment", or nil.
    def lost_hold_line
      record = @lesson.lost_hold
      return if other_payer || !record&.unresolved?(@now) || record.out_of_reach?

      "We can't hold the payment for this lesson any more. " +
        (may_pay? ? record.next_step(coach_first_name) : "It can't be fixed while HiCoach is closed.")
    end

    # The same while Airwallex can't be reached: there is nothing for them to fix, so no button. Or nil.
    def out_of_reach_alert
      record = @lesson.lost_hold
      return if other_payer || !record&.unresolved?(@now) || !record.out_of_reach?

      "HiCoach can't reach the bank to hold the payment for this lesson. Nothing is wrong with your card, and HiCoach keeps trying. " \
        "#{record.waiting? ? "Until it's held, #{coach_first_name} can call the lesson off." : "#{coach_first_name} is still teaching it."}"
    end

    # A lesson still owed for (Payments::Unpaid): the line above "See what's owed", or nil. "Your card" is where it is paid.
    def owed_line
      charge = @lesson.unpaid_charge
      return if other_payer || charge.nil? || charge.paid? || !Payments.on?

      "This lesson isn't paid yet: #{charge.why}. Pay it on Your card."
    end

    # A lesson link still waiting for the student is confirmed on its own page, and a booking that became
    # a group class has the class's.
    def link_path
      return "/g/#{@lesson.group_class.shared_code}" if @lesson.status == "class_made"

      link = @lesson.lesson_link || @lesson.recurring_series&.lesson_link
      "/l/#{link.display_code}" if link && @lesson.status == "waiting_for_student"
    end

    # For another time for a skipped week: "Instead of Chloe's weekly lesson on Sat 26 Dec, which was
    # skipped."; else nil.
    def make_up_line
      return unless @lesson.make_up?

      whose = @lesson.learner.user_id == @user.id ? "your" : "#{Family.first_name(@lesson.learner.name, @user)}'s"
      "Instead of #{whose} weekly lesson on #{Copy.day(SkippedWeeks.made_up_starts_at(@lesson))}, which was skipped."
    end

    # The address of the page that reports weather; nil when it can't be reported now (from 1.5
    # hours before the lesson until it ends, once).
    def weather_path
      "/home/lessons/#{@lesson.id}/weather" if Weather::StudentReport.open?(@lesson, now: @now)
    end

    # Weather on this lesson: a report waiting for the coach, the coach's answer, or weather that
    # stopped play; nil with none. A weather cancellation is said by intro. charge: with what it takes (stopped_charge),
    # for a notice, which has no payment line of its own.
    def weather_line(charge: false)
      report = @lesson.student_weather_report
      return waiting_weather_line(report) if report&.answerable?
      # The coach can stop the lesson after saying no to an earlier report: what stopped it is what counts.
      return stopped_line(@lesson.weather_report, charge: charge) if @lesson.weather_report
      # A lesson cancelled after the coach's no (a no-show, say) is charged as its cancellation says, not in full.
      # One HiCoach gave something back for says so under Disagreement.
      return if report&.status != "declined" || @lesson.status == "cancelled" || @lesson.refunded_by_hicoach?

      later = report_later_line unless @now < @lesson.starts_at
      [ "#{coach_first_name} said no to the weather report, so #{declined_outcome}.", later ].compact.join(" ")
    end

    # What a lesson weather stopped takes, for its notices: "S$60 is charged to your card when the lesson ends.", "S$60 was
    # charged to your card." or "30 min of credit is used and S$40 is charged to your card when the lesson ends." nil unless
    # the card's part is held or taken: what isn't paid yet is said elsewhere.
    def stopped_charge
      return if !Payments.on? || Payments::TakenEarly.paid_line(@lesson)

      payment = Lessons::Payment.new(@lesson, now: @now)
      taken = CardPayment.taken(@lesson)&.charged_cents
      return if taken.nil? && payment.card_cents.positive? && !hold_for(payment.card_cents)

      cents = taken || payment.card_cents
      card = "#{Copy.money(cents)} #{taken ? 'was' : 'is'} charged to #{whose_card} card#{' when the lesson ends' if !taken && @now < @lesson.ends_at}" if cents.positive?
      credit = "#{Copy.credits(payment.credit_minutes)} is used" if payment.credit_minutes.positive?
      "#{[ credit, card ].compact.join(' and ')}." if credit || card
    end

    # What a "no" to a weather report leaves: before the lesson starts it goes ahead as booked; once it
    # has started or ended, it is paid for in full (spec, "A student's weather report").
    def declined_outcome = @now < @lesson.starts_at ? "the lesson goes ahead as booked" : Copy.full_charge(@lesson, now: @now, it: "the lesson")

    # The address of the page that says the coach didn't show up; nil when that can't be reported now
    # (from 10 minutes into the lesson until it ends).
    def no_show_path
      "/home/lessons/#{@lesson.id}/no-show" if NoShows::Report.open?(@lesson, now: @now)
    end

    # A report that the coach didn't show up: waiting for the coach, or the coach's no; else nil. One
    # that was accepted is said by intro, and a no is dropped once HiCoach gave something back for the lesson.
    def no_show_line
      report = @lesson.no_show_report
      if report&.answerable?
        who = report.reported_by_id == @user.id ? "You" : Copy.first_name(report.reported_by.name)
        "#{who} reported that #{coach_first_name} didn't show up. #{coach_first_name} can answer until #{report.answer_by_words}. " \
          "If #{coach_first_name} doesn't, the lesson is cancelled and #{NoShowPage.money(@lesson, @user)}."
      elsif report&.status == "declined" && !@lesson.refunded_by_hicoach?
        charge = Cancellations::Rules.free?(@lesson) ? "" : ", so #{Copy.full_charge(@lesson, now: @now)}"
        [ "#{coach_first_name} says the lesson went ahead#{charge}.", report_later_line ].compact.join(" ")
      end
    end

    # Where the button that takes the report back posts, while the coach hasn't answered; else nil.
    def no_show_take_back_path
      "/home/lessons/#{@lesson.id}/no-show/take_back" if @lesson.no_show_report&.answerable?
    end

    def no_show_take_back_label
      @lesson.ends_at > @now ? "#{coach_first_name} is here now" : "#{coach_first_name} did come"
    end

    # What was written when one side disagrees about the lesson (Disagreements::Page), or the form to
    # do it in.
    def disagreement
      @disagreement ||= Disagreements::Page.new(@lesson, side: "student", viewer: @user, now: @now)
    end

    # The address of the page for disagreeing, or for answering Daniel; nil when nothing can be sent now.
    def disagree_path
      "/home/lessons/#{@lesson.id}/disagree" if disagreement.writable?
    end

    # The address of the page for adding photos and PDFs to words already sent; nil when none can be.
    def add_files_path
      "/home/lessons/#{@lesson.id}/disagree/files" if !disagreement.writable? && disagreement.files_form
    end

    # Label and value pairs, for the app's lesson screen too. The day, the length and whose lesson it is are at the
    # top (heading, who_line) and not said again here. A booking offering several times lists them. Nobody paid for a
    # lesson that was cancelled or declined with nothing charged.
    def rows
      [
        ([ "Times", @lesson.times.map { Copy.day_time(_1.starts_at) }.join("; ") ] if offers_several?),
        ([ "Repeats", repeats_line ] if weekly?),
        ([ "Place", Places.line(@lesson) || "Agree with #{coach_first_name}" ] if @lesson.location_name || !past?),
        ([ "Court", court_line ] if court_line),
        ([ "Paid by", other_payer.name ] if other_payer && (payment_line || %w[cancelled declined].exclude?(@lesson.status))),
        *price_rows,
        ([ "Payment", payment_line ] if payment_line)
      ].compact
    end

    # The price while it is still to be paid. A booking that asks for a group class has the price for each number of
    # students instead. A lesson that is over has what was paid (payment_line), with the distance charge that is part
    # of it, and with a promo code also the full price and what the code took off (spec, "Promo codes", what the
    # student reads).
    def price_rows
      return GroupClasses::AskedFor.student_rows(@lesson, coach_first_name) if @lesson.for_class? && @lesson.status == "waiting_for_coach"

      price = price_line
      return [ distance_row(@lesson.surcharge_cents), [ "Price", price ] ].compact if price
      return [] if Credits::Settle.gone_back?(@lesson)

      promo = promo_row
      [ distance_row(Lessons::Payment.new(@lesson, now: @now).surcharge_cents),
        *([ [ "Price", Copy.money(@lesson.price_cents) ], [ "Promo code", promo ] ] if promo) ].compact
    end

    def distance_row(cents) = ([ "Distance charge", Copy.money(cents) ] if cents.positive?)

    # How a lesson still to be paid is paid: "1 h of credit", "S$80", or "30 min of credit, S$40". It
    # follows the credit reserved for the lesson, also credit the payer got after booking it
    # (Credits::TopUp). A past lesson has what was really paid instead (payment_line), and one that
    # isn't happening has neither.
    def price_line
      return if payment_line || %w[cancelled declined].include?(@lesson.status)
      return Copy.old_app_paid(@lesson) if @lesson.paid_in_old_app

      payment = Lessons::Payment.new(@lesson, now: @now, confirming: @user)
      credit = payment.credit_minutes
      card = Copy.card_price_of(payment, whose: whose_card)
      return card if credit.zero?

      [ Copy.credits(credit), (card if payment.lesson_part_cents.positive?) ].compact.join(", ")
    end

    # A lesson that is over, or was cancelled and charged, says what its code took off beside the price:
    # "SUMMER10: S$40 off". Nil with no code, or when the code took nothing off.
    def promo_row
      payment = Lessons::Payment.new(@lesson, now: @now)
      off = payment.promo_off_in_all_cents
      "#{payment.promo_code.code}: #{Copy.money(off)} off" if off.positive?
    end

    def note_for_student = @lesson.coach_note_for_student.presence

    def note_for_coach = @lesson.student_note_for_coach.presence

    # The coach's note for the student from the previous lesson, until this one has its own (Coach::PreviousNotes,
    # whose rule it is); nil too for a login that can't open the lesson the note was written on.
    def previous_note
      @previous_note ||= Coach::PreviousNotes.new(@lesson, now: @now).note_for_student&.then { _1 if Family.member?(@user, _1.lesson) }
    end

    # The notes, as the app's lesson screen labels them: [["From Daniel", text], ["From you", text]], the
    # first "From Daniel · previous lesson, Sat 5 Dec" until the coach writes one for this lesson, the
    # second "From Lisa" when the other parent booked the lesson. Only the ones written.
    def notes
      before = previous_note
      [ before ? [ "From #{coach_first_name} · previous lesson, #{Copy.day(before.from)}", before.text ] : [ "From #{coach_first_name}", note_for_student ],
        [ "From #{other_payer ? Copy.first_name(other_payer.name) : 'you'}", note_for_coach ] ].select(&:last)
    end

    # How a past lesson was paid (PaymentLine); nil for one still to come.
    def payment_line = @payment_line ||= (PaymentLine.new(@lesson, @user).call if past?)

    # What a lesson the coach didn't come to costs, and the credit that came back: here and in its notice. Never that
    # nothing is charged when a charge's answer was lost; nothing about the card once staff have settled that.
    def no_show_money
      cancellation = @lesson.cancellation
      if cancellation && money_back.nil? && (still_checking? || CardPayment.taken_and_settled?(@lesson))
        return [ (CardPayment::STILL_CHECKING if still_checking?), credit_back(cancellation) ].compact.join(" ")
      end

      @lesson.paid_in_old_app || !cancellation ? Copy.no_show_money(@lesson) : not_charged(cancellation)
    end

    # The other parent, who pays for this lesson, when the login doesn't; else nil.
    def other_payer = Family.payer_for(@user, @lesson)

    def weekly? = @lesson.recurring_series && %w[active waiting_for_coach].include?(@lesson.recurring_series.status)
    def repeats_line = "Every #{Coach::RescheduleLines.pattern_start(@lesson).strftime('%A')}"

    private

    # What the lines about the card say first while a request waits to move the lesson to a time that is too soon for it
    # (CardFirst): by when is said for the time it has now.
    def if_it_stays
      "If the lesson stays on #{Copy.day_time(@lesson.starts_at)}, " if (request_card || own_request_card)&.card_first_line
    end

    # After the coach's no to a report, while "Report" isn't on the page yet: it comes when the lesson ends.
    def report_later_line = (Disagreements::Page.later_line if @now < @lesson.ends_at && !@lesson.disagreement)

    # Who cancelled, or what did, and whether it was charged: every reason a Cancellation has is worded.
    def cancelled_line
      cancellation = @lesson.cancellation
      return unless cancellation

      on = Copy.day(cancellation.cancelled_at)
      case cancellation.reason
      when "student"
        cancelled = if cancellation.cancelled_by_id == coach.user_id then "#{coach_first_name} cancelled #{this_lesson(on)} because you asked."
        else "#{who_did(cancellation.cancelled_by)} cancelled #{this_lesson(on)}."
        end
        charge = late_charge(cancellation)
        why = Copy.cancel_detail("student", cancellation.detail)
        [ cancelled, ("Reason: #{why}." if why), charge ].compact.join(" ")
      when "no_answer_from_coach" then "#{coach_first_name} didn't answer in time.#{' Nothing is charged.' unless cancellation.in_old_app?}"
      when "request_withdrawn" then "#{who_did(cancellation.cancelled_by)} took this request back on #{on}. #{not_charged(cancellation)}"
      when "link_declined" then "#{who_did(cancellation.cancelled_by)} declined #{this_lesson(on)}. Nothing is charged."
      when "student_holiday" then holiday_line(cancellation)
      when "weather" then weather_cancelled_line(cancellation)
      when "coach_no_show" then "This lesson was cancelled because #{coach_first_name} didn't show up. #{no_show_money}".strip
      when "coach_holiday" then "This lesson was cancelled for #{coach_first_name}'s holiday#{dates_of(cancellation.coach_holiday)}. #{not_charged(cancellation)}"
      when "week_skipped" then "#{week_skipped_reason} #{not_charged(cancellation)}"
      when "another_booking_accepted" then TAKEN_LINE
      when "no_answer_from_student" then "Nobody accepted this lesson before it ended. Nothing is charged."
      when "failed_hold"
        return out_of_reach_line(cancellation) if cancellation.out_of_reach?
        if cancellation.approval_shut?
          return "This lesson was cancelled because the payment couldn't be approved while HiCoach was closed. #{not_charged(cancellation)}"
        elsif cancellation.not_approved?
          return "This lesson was cancelled because #{other_payer ? Copy.first_name(other_payer.name) : "you"} didn't approve the payment in time. #{not_charged(cancellation)}"
        end

        why = Payments::HoldFailed.no_card?(@lesson) ? "no card was saved" : "the payment for it couldn't be held"
        "This lesson was cancelled because #{why}. " \
        "#{still_checking? ? [ CardPayment::STILL_CHECKING, credit_back(cancellation) ].compact.join(" ") : not_charged(cancellation)}"
      when "series_cancelled"
        "This lesson was cancelled because the weekly lessons stopped: the payment couldn't be held " \
        "#{Payments::HoldFailed::SERIES_LIMIT} times. #{not_charged(cancellation)}"
      when SwitchedOff::REASON then [ SwitchedOff::LINE, credit_gone ].compact.join(" ")
      when "coach"
        why = [ Copy.cancel_detail("coach", cancellation.detail), cancellation.note.presence ].compact
        [ "#{coach_first_name} cancelled #{this_lesson(on)}.", not_charged(cancellation),
          ("#{coach_first_name}'s reason: #{why.join('. ')}" if why.any?) ].compact.join(" ")
      end
    end

    def still_checking? = CardPayment.still_checking?(@lesson)
    def money_back = Payments::PlaceMoneyBack.lesson_line(@lesson, whose: whose_card)

    # Airwallex couldn't be reached to hold the payment (Payments::OutOfReach): it wasn't their card.
    def out_of_reach_line(cancellation)
      money = still_checking? ? CardPayment::STILL_CHECKING : "Nothing was charged, and nothing is wrong with #{whose_card} card."
      [ "HiCoach couldn't reach the bank to hold the payment for this lesson, so it's cancelled. #{money}", *credit_after(cancellation) ].compact.join(" ")
    end

    # "Daniel cancelled this lesson for the weather on Sat 12 Dec. S$80 is charged to your card. 1 credit refunded, 10 left
    # for booked or new lessons with Daniel." Booked too: credit that comes back goes first to the lessons already booked
    # that no credit pays for yet (Credits::TopUp).
    def weather_cancelled_line(cancellation)
      back = cancellation.rules_credit_back_minutes
      money = if !cancellation.charged? then "Nothing is charged."
      elsif back.positive? && nothing_came? then nothing_came_line
      elsif back.positive? then "#{weather_charge} #{weather_credit(back)}"
      else weather_charge
      end
      what = @named ? "#{@named} for the weather" : "this lesson for the weather on #{Copy.day(cancellation.cancelled_at)}"
      "#{coach_first_name} cancelled #{what}. #{money}"
    end

    # Its credit waited for a charge that never came (Credits::AfterPayment), so neither did. Not while the credit waits
    # for another lesson's money.
    def nothing_came?
      never_charged? && @lesson.credit_batches.none? { _1.source == "weather" } &&
        [ nil, @lesson.id ].include?(Credits::AfterPayment.owing(@lesson, now: @now)&.id)
    end

    def nothing_came_line
      "Nothing was charged to #{whose_card} card, and no credit came back.#{' HiCoach has been asked to look at it.' if Payments::WithoutCard.told?(@lesson)}"
    end

    # What a lesson cancelled for the weather takes from the card: nothing when credit paid for all of it, as that credit
    # comes back. Recommended: Claude's choice, 23 Dec 2026.
    def weather_charge
      return "Nothing was charged to #{whose_card} card." if never_charged?
      return "It is charged." if @lesson.paid_in_old_app || Credits::AfterPayment.waiting_minutes(@lesson, now: @now).positive?

      taken = CardPayment.taken(@lesson)
      cents = taken&.charged_cents || @lesson.unpaid_charge&.amount_cents || Lessons::Payment.new(@lesson, now: @now).card_cents
      if cents.zero? then "Nothing is charged to #{whose_card} card."
      elsif taken then "#{Copy.money(cents)} was charged to #{whose_card} card."
      elsif @lesson.unpaid_charge then "It is charged."
      else "#{Copy.money(cents)} is charged to #{whose_card} card."
      end
    end

    # "It was a late cancellation, so the lesson is charged." and, when the coach gave credit back
    # afterwards (Waivers::Set), "Daniel gave credit back: 1.5 credits refunded, 10 left."; or not_charged.
    def late_charge(cancellation)
      return not_charged(cancellation) unless cancellation.charged?

      gave = " #{coach_first_name} gave credit back: #{refunded(cancellation.waived_minutes)}." if cancellation.waived_minutes.to_i.positive?
      code = Lessons::Payment.new(@lesson, now: @now).late_free_code
      charge = if code then ". #{Copy.code_paid_all(code)}"
      elsif never_charged? then ", but nothing was charged to #{whose_card} card."
      else ", so the lesson is charged."
      end
      "It was a late cancellation#{charge}#{gave}"
    end

    # A cancellation the card should have paid for whose charge never came and no longer will: nobody could take it in
    # 30 days, or there was no card while staff had stopped the cards (Payments::Charge.cancellations_owed). Of one cancelled
    # in the old app only that app knows.
    def never_charged?
      return @never_charged if defined?(@never_charged)

      @never_charged = Payments.on? && !@lesson.paid_in_old_app && !@lesson.cancellation.in_old_app? && @lesson.unpaid_charge.nil? && CardPayment.taken(@lesson).nil? &&
        !still_checking? && !CardPayment.taken_and_settled?(@lesson) && Lessons::Payment.new(@lesson, now: @now).card_cents.positive? &&
        Payments::Charge.still_to_charge(id: @lesson.id, now: @now).none? && !new_card_pays?
    end

    # Whoever pays had a card before it was called off, so one they add within those 30 days, in place of a card that has
    # stopped, is still charged for it.
    def new_card_pays?
      cancelled_at = @lesson.cancellation.cancelled_at
      cancelled_at >= @now - Payments::Charge::LATE_CHARGE_FOR && PaymentCard.exists?(user_id: @lesson.payer_id, created_at: ..cancelled_at)
    end

    # "Nothing is charged." and, for a lesson paid with credit, "1 credit refunded, 10 left." or that it had expired. A lesson
    # cancelled in the old app says nothing of a charge (Cancellation#in_old_app?), so nil when it had no credit either.
    def not_charged(cancellation)
      [ money_back || ("Nothing is charged." unless cancellation.in_old_app?), (let_go_line(cancellation) unless @named), *credit_after(cancellation) ].compact.join(" ").presence
    end

    # What the payer's bank has of it only for who paid, and here only until the page has a Payment row, which says it then.
    def credit_after(cancellation)
      back = credit_back(cancellation)
      [ back, credit_gone(part: back.present?), (Credits.bank_line(@lesson) unless other_payer || past?) ]
    end

    def credit_gone(part: false)
      Credits.gone_line([ @lesson ], now: @now, part: part, payer: (Copy.first_name(other_payer.name) if other_payer))
    end

    def let_go_line(cancellation) = CardPayment.let_go_line(@lesson, whose: whose_card, when_cancelled: cancellation.cancelled_at)

    def credit_back(cancellation)
      minutes = Credits.back_minutes(@lesson, on: Credits.today(cancellation.cancelled_at))
      "#{refunded(minutes, left: Credits.left_then(@lesson, minutes))}." if minutes.positive?
    end

    # "1 credit refunded, 10 left". What is left is said when these minutes are all that came back for the lesson: with
    # more than one sum, the Payment row says it with the total (PaymentLine).
    def refunded(minutes, left: @lesson.credit_left_minutes)
      total = @lesson.credit_batches.sum(&:minutes)
      left = nil unless total.zero? || total == minutes
      Credits::Said.refunded(minutes, left: left, whose: (Copy.first_name(other_payer.name) if other_payer))
    end

    def this_lesson(on) = @named || "this lesson on #{on}"

    # "You reported that weather stopped play at 10:20 am. Daniel can agree or say no until 12:00 pm.
    # If Daniel doesn't answer by then, your report is accepted."
    def waiting_weather_line(report)
      who = report.reported_by_id == @user.id ? "You" : Copy.first_name(report.reported_by.name)
      what = if report.before_start? then "#{who} asked #{coach_first_name} to cancel for the weather."
      else "#{who} reported that weather stopped play at #{Copy.time(report.stopped_at)}."
      end
      "#{what} #{coach_first_name} can agree or say no until #{WeatherPage.at(report.answer_by, now: @now)}. " \
        "If #{coach_first_name} doesn't answer by then, the report is accepted."
    end

    # "Weather stopped play at 10:20 am: 30 min played. 0.5 credits refunded, 3.5 left for booked
    # or new lessons with Daniel."
    def stopped_line(report, charge: false)
      back = report.rules_credit_back_minutes
      [ "Weather stopped play at #{Copy.time(report.stopped_at)}#{Weather.played_words(report.played_minutes, report.unplayed_minutes)}",
        (stopped_charge if charge), (weather_credit(back) if back.positive?) ].compact.join(" ")
    end

    # "1 credit refunded, 10 left for booked or new lessons with Daniel.", or for a lesson that isn't paid (Credits::AfterPayment)
    # "S$80 isn't paid yet. Once it is, you get 1 credit for booked or new lessons with Daniel."
    def weather_credit(minutes)
      waiting = Credits::AfterPayment.waiting_minutes(@lesson, now: @now)
      given = minutes - waiting
      lines = []
      lines << "#{refunded(given)} for booked or new lessons with #{coach_first_name}." if given.positive?
      if waiting.positive?
        who = other_payer ? "#{Copy.first_name(other_payer.name)} gets" : "you get"
        owing = Credits::AfterPayment.owing(@lesson, now: @now)
        which = " for the lesson on #{Copy.day(owing.starts_at)}" if owing.id != @lesson.id
        lines << "#{Copy.money(Credits::AfterPayment.owed_cents(owing, now: @now))}#{which} isn't paid yet. Once it is, " \
                 "#{who} #{Credits::Said.to_come(waiting)}#{' more' if given.positive?} for booked or new lessons with #{coach_first_name}."
      end
      lines.join(" ")
    end

    # "This lesson was cancelled for Chloe's holiday, Sat 19 Dec – Sat 2 Jan. Nothing is charged."
    def holiday_line(cancellation)
      whose = @lesson.learner.user_id == @user.id ? "your" : "#{Family.first_name(@lesson.learner.name, @user)}'s"
      "This lesson was cancelled for #{whose} holiday#{dates_of(cancellation.student_holiday)}. #{late_charge(cancellation)}"
    end

    # ", Sat 19 Dec – Sat 2 Jan"; nil for a holiday removed since, or whose dates no longer have the lesson in them.
    def dates_of(holiday) = (", #{HolidaysPage.dates(holiday.starts_on, holiday.ends_on)}" if holiday&.covers?(@lesson.starts_at, @lesson.ends_at))

    # Why this week of the weekly lessons was skipped, as the page for picking another time says it:
    # "Daniel skipped this week."
    def week_skipped_reason
      record = skipped_record or return "This week was skipped."
      week = SkippedWeeks::Week.new(record: record, series: record.recurring_series, starts_at: nil, ends_at: nil, pick_by: nil)
      SkippedWeekPage.reason(week, @user).upcase_first
    end

    # A request the coach declined or didn't answer.
    def came_to_nothing? = @lesson.status == "declined" || @lesson.cancellation&.reason == "no_answer_from_coach"

    def skipped_record = @lesson.series_weeks.find { _1.status == "skipped" }

    # "S$80 is held on your card, not taken." while a booking's hold waits with it; else nil. A hold
    # for more than the card now pays (credit came after it) says what is taken from it, and one with
    # nothing left to pay isn't said: it is being let go (CardHoldsJob).
    def held_line
      payment = @lesson.card_payments.find(&:held?)
      to_pay = Lessons::Payment.new(@lesson, now: @now).card_cents
      return unless payment && to_pay.positive?

      whose = whose_card
      if payment.taken_early_at
        back = Payments::TakenEarly.back_clause(@lesson, now: @now, taken: payment, for_payer: whose == "your", money: "it",
                                                credit_for: " for booked or new lessons with #{coach_first_name}")
        return "#{Payments::TakenEarly.paid_line(@lesson, whose: whose)} If the #{asked_for} isn't booked, #{back}."
      end

      line = "#{Copy.money(payment.amount_cents)} is held on #{whose} card, not taken. It is let go if the #{asked_for} isn't booked."
      return line unless payment.amount_cents > to_pay

      "#{line} If it is, #{Copy.money(to_pay)} is charged when the #{asked_for} ends and the rest goes back to #{whose} card."
    end

    def asked_for = @lesson.for_class? ? "class" : "lesson"

    # "S$80 is held on your card, not taken. It is charged when the lesson ends.", on a booked lesson: only once the
    # hold is there, and for no less than the card pays (a lesson that came to cost more waits for its new hold). While a
    # report that the coach didn't show up waits for an answer, nothing is charged (CardChargesJob), so only the hold is said.
    def booked_held_line
      to_pay = Lessons::Payment.new(@lesson, now: @now).card_cents
      held = hold_for(to_pay) or return

      line = "#{Copy.money(held.amount_cents)} is held on #{whose_card} card, not taken."
      return line if @lesson.no_show_report&.answerable?
      return "#{line} It is charged when the lesson ends." if held.amount_cents == to_pay

      "#{line} #{Copy.money(to_pay)} is charged when the lesson ends and the rest goes back to #{whose_card} card."
    end

    # The hold on the card, when it is for no less than the card pays; else nil.
    def hold_for(to_pay) = (@lesson.card_payments.find(&:held?)&.then { _1 if _1.amount_cents >= to_pay } if to_pay.positive?)

    # "S$80 is paid by card.", as the booking page says it (BookingPage#rest_line), while the lesson is too far ahead for
    # its hold. Not for a class, whose price depends on how many join, nor for someone whose card is never asked,
    # nor while a package that renews may yet pay for what the card would (Packages::Renew.coming_for?).
    def by_card_line
      return if !Payments.on? || @lesson.for_class? || @lesson.starts_at <= @now + Lessons::Payment::HOLD_DAYS_BEFORE.days || Payments::PlaceHold.left_alone?(@lesson)

      payment = Lessons::Payment.new(@lesson, now: @now)
      return if payment.card_cents.zero? || (payment.lesson_part_cents.positive? && Packages::Renew.coming_for?(@lesson, now: @now))

      "#{Copy.money(payment.card_cents)} is paid by card."
    end

    def whose_card = other_payer ? "#{Copy.first_name(other_payer.name)}'s" : "your"

    # "You", or the other parent's first name.
    def who_did(person)
      person.nil? || person.id == @user.id ? "You" : Copy.first_name(person.name)
    end

    def court_line
      case @lesson.court_booker
      when "student" then other_payer ? "#{Copy.first_name(other_payer.name)} books it" : "You book it"
      when "coach" then "#{coach_first_name} books it"
      end
    end
  end
end
