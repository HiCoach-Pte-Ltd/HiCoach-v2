module Disagreements
  # What one side sees of a disagreement about a lesson, on the student's lesson page and on the
  # coach's lesson screen, and the form they write in. Every sentence is written here. One about a student's place
  # in a group class (ClassPage) says "class" where a lesson's says "lesson".
  class Page
    # files: what that side added, each { id, label } (Files.named).
    Message = Data.define(:label, :text, :files)

    TITLE = "Disagreement".freeze
    LATE_TITLE = "Money given back".freeze
    FORM_TITLE = "Report a problem with this lesson".freeze
    ANSWER_TITLE = "Your side".freeze
    FIELD = "What happened?".freeze
    FILES_LABEL = "Add photos or PDFs".freeze
    # The form's button, and the way back from it, on hicoach.app's pages and the app's screen.
    SEND_LABEL = "Send".freeze
    BACK_LABEL = "Back to the lesson".freeze

    # For a lesson, or for a student's place in a group class.
    def self.for(subject, side:, viewer:, now:)
      (subject.is_a?(GroupClassPlace) ? ClassPage : self).new(subject, side: side, viewer: viewer, now: now)
    end

    # The words as sent to the form: NUL characters dropped, and a line break counted once, as the box counts
    # it; anything but text is no words (Write then refuses disagree_text).
    def self.text_sent(value)
      value.delete("\u0000").gsub("\r\n", "\n") if value.is_a?(String)
    end

    # Said with the coach's no to a no-show or weather report, on the lesson and in the notice.
    def self.later_line(noun = "lesson") = "If you disagree, you can report it for #{HOURS} hours after the #{noun}."

    # Refuses (cant_disagree, as Write does) unless this side can write now. Asked before Write, which
    # checks the files first, so a second send of the same words and files is told it was sent already.
    def self.check_writable!(lesson, side:, now:)
      return if Disagreements.writable?(lesson, side: side, now: now)

      raise Disagreements.refused("cant_disagree", lesson)
    end

    # side: "student" or "coach"; viewer: the login looking.
    def initialize(lesson, side:, viewer:, now:)
      @lesson = lesson
      @side = side
      @viewer = viewer
      @now = now
      @disagreement = lesson.disagreement
    end

    # What it is about: the Lesson, or the GroupClassPlace.
    def subject = @lesson

    # The disagreement as the app's screens show it, coach and student alike; nil when nobody wrote.
    def box
      return unless any?

      { title: title, line: line, messages: messages.map(&:to_h), add_files: (files_form unless writable?) }
    end

    # The form this side writes in, while it can disagree or answer the other side; nil otherwise.
    def form
      return unless writable?

      { label: open_label, title: form_title, lines: form_lines, field: FIELD, max_length: Disagreement::MAX_LENGTH, files: files_form }
    end

    def any? = !@disagreement.nil?
    def title = @disagreement&.hicoach_pays? ? LATE_TITLE : TITLE
    def writable? = Disagreements.writable?(@lesson, side: @side, now: @now)
    def answering? = any?

    # Who wrote what, and HiCoach's decision, oldest first.
    def messages
      [ (message(@disagreement.opened_by, @disagreement.reason, @disagreement.side) unless @disagreement.hicoach_pays?),
        (message(@disagreement.replied_by, @disagreement.reply, Disagreement::SIDES.without(@disagreement.side).first) if @disagreement.replied_at),
        (Message.new(label: "HiCoach wrote", text: @disagreement.decision, files: []) if @disagreement.decided?) ].compact
    end

    # Where it stands: "Lisa disagrees about this lesson. Send your side, then HiCoach decides. Your
    # pay for it waits until then."
    def line
      return decided_line if @disagreement.decided?

      [ standing, ("Your pay for it waits until then." if @side == "coach" && pay_waits?) ].compact.join(" ")
    end

    # "S$80 couldn't be sent back to your card.", for the notice of a refund that failed; nil when none has.
    def refund_failed_line
      money_back.filter_map do |cents, refunds|
        why = not_sent(refunds, "your")
        bank_gave_it_back(cents, refunds) || "#{Copy.money(cents)} #{why}" if why
      end.join(" ").presence
    end

    # The button that opens the form, or the form's title: for disagreeing, or for answering. The button
    # says "Report" (Joshua, 12 Dec 2026); what it opens is still called a disagreement everywhere else.
    def open_label = answering? ? "Send your side" : "Report"
    def form_title = answering? ? ANSWER_TITLE : FORM_TITLE.sub("this lesson", about)
    def back_label = BACK_LABEL.sub("lesson", noun)

    def form_lines
      if answering?
        [ "#{other_name} sees what you write. HiCoach then decides with both sides, and you're both told.", "You can send this once." ]
      else
        [ "Say what's wrong with how #{about} was recorded or charged. #{other_name} sees what you write and can answer. " \
          "HiCoach then decides, and you're both told.",
          "You can send this once, until #{Copy.day_time(Disagreements.until(@lesson))}." ]
      end
    end

    # Adding files: with the words, or to the words this side has sent, until HiCoach decides. nil when
    # it can't add any. { label, line, left, max_bytes }, the same on the web and in the app.
    def files_form
      return unless writable? || Disagreements.files_addable?(@lesson, side: @side)

      left = DisagreementFile::MAX_EACH_SIDE - sent_files(@side).size
      return unless left.positive?

      { label: FILES_LABEL, line: files_line(left), left: left, max_bytes: DisagreementFile::MAX_BYTES }
    end

    # After files are added to words already sent.
    def files_added_line = "Added. #{other_name} is told."

    # After the words are sent.
    def sent_line = "Sent. #{other_name} is told, and HiCoach looks into it."

    private

    # "lesson" or "class", and what it is about.
    def noun = "lesson"
    def about = "this #{noun}"
    # The same in a sentence that names this person already.
    def about_from(_person) = about

    def decided_line
      case @disagreement.outcome
      when "refunded" then [ "HiCoach looked into it.", *(@side == "coach" ? given_back_for_coach : given_back_for_student) ].join(" ")
      when "charged" then "HiCoach looked into it and decided the #{noun} went ahead#{how_charged}"
      else [ "HiCoach looked into it and the #{noun} stays as it is.", already_back ].compact.join(" ")
      end
    end

    def how_charged
      return ". There is nothing to pay for it." if nothing_to_pay?

      # The account of whoever pays is switched off or closed. It doesn't say so: another parent reads this too.
      cents = ChargeAfterAll.for(@lesson, now: @now).not_charged_cents if not_charged_yet?
      return ". #{Copy.money(cents)} for it can't be charged right now#{", so you aren't paid for it yet" if @side == "coach"}." if cents
      return ". HiCoach has paid you for it." if @side == "coach" && still_to_pay? && @lesson.unpaid_charge&.covered?

      paid = " You're paid once #{payer_name}'s payment goes through." if @side == "coach" && still_to_pay?
      "#{charged_line}#{paid}"
    end

    def charged_line = ", so #{Copy.full_charge(@lesson, now: @now)}."
    def not_charged_yet? = @lesson.status == "confirmed"

    # A lesson charged after all waits for its charge, or is owed when the card said no.
    def still_to_pay?
      return !nothing_to_pay? if @lesson.status == "confirmed"

      @lesson.unpaid_charge && !@lesson.unpaid_charge.paid?
    end

    def nothing_to_pay? = Lessons::Payment.new(@lesson, now: @now).nothing_to_pay?

    # What somebody at HiCoach had given back at Airwallex before the decision.
    def already_back
      cents = @disagreement.by_hand_cents
      return unless cents.positive?

      [ "#{Copy.money(cents)} already went back to #{payer.id == @viewer.id ? 'your' : "#{payer_name}'s"} card.",
        (who_pays_by_hand(cents, @disagreement.by_hand_coach_cents) if @side == "coach") ].compact.join(" ")
    end

    # Nil for a decision from before staff said who pays.
    def who_pays_by_hand(cents, off)
      if off.nil? then nil
      elsif off.zero? then "HiCoach pays it, so nothing comes off your wallet for it."
      elsif off < cents then "#{Copy.money(off)} of it comes off your wallet."
      elsif @lesson.card_payments.flat_map(&:card_disputes).any?(&:money_taken?)
        "You pay it. With what the bank took back, never more than the payment comes off your wallet."
      else "It comes off your wallet."
      end
    end

    # "S$80 goes back to your card. The bank can take some days to show it."; "went back" once it has.
    def given_back_for_student
      yours = payer.id == @viewer.id
      credit, taken = @disagreement.values_at(:refunded_credit_minutes, :credit_taken_back_minutes)
      whose = yours ? "your" : "#{payer_name}'s"
      [ *money_back.map { |cents, refunds, to|
          bank_gave_it_back(cents, refunds) || "#{Copy.money(cents)} #{not_sent(refunds, whose) || "#{sent_back?(refunds) ? 'went' : 'goes'} back to #{whose} #{to}. The bank can take some days to show it."}"
        },
        already_back,
        ("#{yours ? "You don't" : "#{payer_name} doesn't"} owe anything for #{about_from(payer)} any more." if let_go?),
        (part_let_go(yours ? "You" : payer_name) if part_let_go?),
        ("#{Credits::Said.refunded(credit, whose: (payer_name unless yours))}#{for_lessons_with}" if credit.positive?),
        (taken_back(taken) if taken.positive?) ].compact
    end

    # "HiCoach takes back the 0.5 credits refunded for this lesson earlier."
    def taken_back(minutes) = "HiCoach takes back the #{Credits::Said.to_come(minutes)} refunded for this lesson earlier."

    # Nobody books a coach whose account is switched off or closed (Identity::Access.bookable?), or with the credit of a
    # payer whose own is: the other parent reads this then.
    def for_lessons_with
      if !Identity::Access.bookable?(@lesson.coach_profile)
        ". #{other_name} isn't taking bookings on HiCoach right now, so write to #{Emails::HELP} about it."
      elsif Identity::Access.refused?(@lesson.payer) then "."
      else " for booked or new lessons with #{other_name}."
      end
    end

    # "S$80 goes back to Lisa's card and comes off your wallet."
    def given_back_for_coach
      credit, taken = @disagreement.values_at(:refunded_credit_minutes, :credit_taken_back_minutes)
      [ *money_back.map { |cents, refunds, to|
          goes, comes = sent_back?(refunds) ? %w[went came] : %w[goes comes]
          from = @disagreement.hicoach_pays? ? ". HiCoach pays it, so nothing #{comes} off your wallet." : " and #{comes} off your wallet."
          bank_gave_it_back(cents, refunds) || "#{Copy.money(cents)} #{not_sent(refunds, "#{payer_name}'s") || "#{goes} back to #{payer_name}'s #{to}#{from}"}"
        },
        already_back,
        cover_for_coach,
        (let_go_for_coach if let_go? || part_let_go?),
        (credit_for_coach(credit) if credit.positive?),
        (taken_back(taken) if taken.positive?) ].compact
    end

    # It doesn't say why no new lesson comes when the payer's account is switched off or closed.
    def credit_for_coach(credit)
      given = "#{Credits::Said.refunded(credit)} to #{payer_name}"
      return "#{given}. You keep what you were paid for it." if Identity::Access.refused?(@lesson.payer)

      "#{given} for booked or new lessons with you. You keep what you were paid for it, so the new lesson pays nothing more."
    end

    # The card has all of what HiCoach gave back (CardRefund, done), or HiCoach refunded one that failed at Airwallex (not_sent).
    # A distance charge sent back by itself isn't that.
    def sent_back?(refunds) = refunds.any? && refunds.all? { _1.done? || _1.failed? }

    # [[ cents, their CardRefunds, "card" ]]: of the lesson's own card payment, then of each package its credit was
    # bought in, for a coach who has left.
    def money_back
      packages = @disagreement.card_refunds.sort_by(&:created_at)
      card = @disagreement.refunded_cents - packages.sum(&:amount_cents)
      [ ([ card, @disagreement.refunds, "card" ] if card.positive?),
        *packages.map { [ _1.amount_cents, [ _1 ], _1.goes_to ] } ].compact
    end

    # The refund that wasn't sent because the payer's bank gave back all they paid, in the words of a package's
    # (Push::Words::Money); nil for any other, and for the other parent. cents, refunds: as money_back has them.
    def bank_gave_it_back(cents, refunds)
      return unless (@side == "coach" || for_payer?) && refunds.any? && refunds.all?(&:bank_gave_all?)

      bank = Copy.money(refunds.first.card_payment.card_disputes.select(&:money_taken?).sum(&:amount_cents))
      return "Your bank gave you back the #{bank} you paid, so the #{Copy.money(cents)} isn't sent as well." unless @side == "coach"

      "#{payer_name}'s bank gave back the #{bank}, so the #{Copy.money(cents)} isn't sent as well.#{" It is off your wallet already." unless @disagreement.hicoach_pays?}"
    end

    def for_payer? = payer.id == @viewer.id

    # When the refund didn't go through, or was held because their bank has the payment; nil when it did or is on its way.
    def not_sent(refunds, whose)
      why = CardRefund.not_sent(refunds, to: "#{whose} #{refunds.first&.goes_to}", for_payer: @side == "coach" || for_payer?) or return

      # What HiCoach refunded at Airwallex instead of one that failed went back too, all of it or a part.
      settled, waiting = refunds.select(&:failed?).partition(&:settled_by_hand?)
      waiting = settled if waiting.empty?
      left = waiting.sum(&:without_enquiry_cents)
      return if waiting.any? && left.zero?
      return "didn't all go back to #{whose} card: #{Copy.money(left)} #{CardRefund.not_sent(waiting)}." if left < waiting.sum(&:amount_cents)

      off = " It is off your wallet already." if @side == "coach" && !@disagreement.hicoach_pays? && refunds.any?(&:waits_for_bank?)
      "#{why}.#{off}#{" HiCoach checks what is still due#{" to you" if whose == "your"}." if refunds.any?(&:back_by_hand?)}"
    end

    # An unpaid lesson HiCoach let go.
    def let_go? = @lesson.unpaid_charge&.paid_to == UnpaidCharge::NOBODY

    # Only part of it: the credit the student used pays for nothing of the lesson, so that much stays owed.
    def part_let_go? = @lesson.is_a?(Lesson) && @lesson.let_go_cents.positive?

    # "You no longer owe S$40 of this lesson. S$40 is still to pay."; the second only until it is paid.
    def part_let_go(who)
      still = " #{Copy.money(@lesson.unpaid_charge.amount_cents)} is still to pay." unless @lesson.unpaid_charge.paid?
      "#{who} no longer #{who == 'You' ? 'owe' : 'owes'} #{Copy.money(@lesson.let_go_cents)} of this lesson.#{still}"
    end

    def let_go_for_coach
      off = -CoachEarning.about(@lesson).where(source: "refund", package_purchase_id: nil).sum(:amount_cents)
      owed = part_let_go? ? part_let_go(payer_name) : "#{payer_name} no longer owes #{Copy.money(@lesson.unpaid_charge.amount_cents)} for #{about_from(payer)}, so you aren't paid that."
      return owed unless off.positive?

      "#{owed} #{part_let_go? ? "#{Copy.money(off)} of what" : "The #{Copy.money(off)}"} HiCoach paid you comes off your wallet."
    end

    # What HiCoach had paid the coach above what the card paid, once it came off with the whole lesson (GiveBack).
    def cover_for_coach
      return if let_go? || part_let_go? || !@lesson.unpaid_charge&.covered?

      off = -CoachEarning.about(@lesson).where(source: "refund", package_purchase_id: nil).sum(:amount_cents)
      cents = off - @disagreement.refunded_cents + @disagreement.card_refunds.sum(&:amount_cents) - @disagreement.by_hand_coach_cents.to_i
      "The other #{Copy.money(cents)} HiCoach paid you for it comes off your wallet too." if cents.positive?
    end

    def payer = @lesson.payer
    def payer_name = Copy.first_name(payer.name)

    def message(person, text, side)
      Message.new(label: "#{person.id == @viewer.id ? 'You' : Copy.first_name(person.name)} wrote", text: text,
                  files: Files.named(sent_files(side)))
    end

    def sent_files(side) = @disagreement ? @disagreement.files.select { _1.side == side } : []

    # "Screenshots work too. Up to 5 files, 10 MB each. Daniel can open them. Once sent, you can't
    # take them back. You can add more until HiCoach decides."
    def files_line(left)
      [ "Screenshots work too.",
        (writable? ? "Up to #{left} files, 10 MB each." : "You can add #{left} more, 10 MB each."),
        "#{other_name} can open them. Once sent, you can't take them back.",
        ("You can add more until HiCoach decides." if writable?) ].compact.join(" ")
    end

    def standing
      if @disagreement.replied_at then "HiCoach has both sides and decides next."
      elsif @disagreement.waits_for?(@side)
        "#{Copy.first_name(@disagreement.opened_by.name)} disagrees about #{about_from(@disagreement.opened_by)}. Send your side, then HiCoach decides."
      else "#{other_name} is told and can send their side. Then HiCoach decides."
      end
    end

    # The other side, by first name: the coach, or the parent who wrote, else who pays.
    def other_name
      return Copy.first_name(@lesson.coach_profile.user.name) if @side == "student"

      writer = @disagreement&.opened_by if @disagreement&.side == "student"
      Copy.first_name((writer || @lesson.payer || @lesson.learner).name)
    end

    def pay_waits? = CoachEarning.about(@lesson).where(card_dispute_id: nil).sum(:amount_cents).positive?
  end
end
