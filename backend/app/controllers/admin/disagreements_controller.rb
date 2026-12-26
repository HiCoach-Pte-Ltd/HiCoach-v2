module Admin
  # The dispute log (spec, "Weather reports, coach no-show and contests", Joshua, 11 Dec 2026):
  # lessons, and places in group classes, a student or coach disagrees about, with what each side wrote. Any staff member sees the
  # page; staff named to approve payouts decide, and send a refund that failed again. The Disagreements
  # link in the bar counts the open ones, the failed refunds and the classes to ask the coach about
  # (Weather::AskTheCoach). What students' banks take back is on Disputes.
  class DisagreementsController < BaseController
    DECIDED_SHOWN = 50
    NOTICES = { "unchanged" => "the %s stays as it is.", "refunded" => "it goes back to the student.",
                "charged" => "the %s is charged within a few minutes." }.freeze

    helper_method :decided_words, :charged_words, :told_words

    # GET /disagreements, and ?decided=all&page=2 for every decided one, a page at a time
    def index
      all = Disagreement.includes(:opened_by, :replied_by, :decided_by, :made_up_by, :files, { card_refunds: :package_purchase },
                                  lesson: [ *Disagreements::GiveBack::READS, { learner: :user, coach_profile: :user } ],
                                  group_class_place: [ :payer, :unpaid_charge, :no_show_report, :month_share, { card_payments: %i[card_refunds card_disputes left_over_payment] },
                                                       { learner: :user, group_class: { coach_profile: :user, places: { student_weather_report: :reported_by } } } ])
      @open = all.undecided.order(:opened_at)
      @decided_count = Disagreement.where.not(decided_at: nil).count
      decided = all.where.not(decided_at: nil).order(decided_at: :desc, id: :desc)
      @decided = params[:decided] == "all" ? in_pages(decided) : decided.limit(DECIDED_SHOWN)
      @came_off = Disagreements::MakeUp.came_off(@decided)
      @failed = CardRefund.waiting_for_staff.includes(:left_over_payment, disagreement: :lesson, class_month: [ :payer, :card_disputes, { group_class_series: { coach_profile: :user } } ],
                                                      package_purchase: [ :payer, :card_disputes, { coach_profile: :user } ],
                                                      card_payment: { left_over_payment: {}, card_disputes: :coach_earnings,
                                                                      lesson: [ :payer, :disagreement, { coach_profile: :user } ],
                                                                      group_class_place: [ :payer, :disagreement, { group_class: { coach_profile: :user } } ] })
                          .order(:created_at).partition(&:due_after_bank?).flatten
      @by_hand = CardRefund.settled_by_hand.includes(:settled_by, card_payment: :payer, class_month: :payer, package_purchase: :payer)
                           .order(settled_at: :desc).limit(DECIDED_SHOWN)
      @now = Time.current
      @to_ask = Weather::AskTheCoach.to_ask(@now)
      @approver = StaffMember.approves_payouts?(current_staff)
      lessons = @open.map(&:subject)
      earned = CoachEarning.where(card_dispute_id: nil)
      @earned = earned.where(lesson_id: lessons.map(&:id)).group(:lesson_id).sum(:amount_cents)
                      .merge(earned.where(group_class_place_id: lessons.map(&:id)).group(:group_class_place_id).sum(:amount_cents))
      cancelled = @open.filter_map(&:lesson).select { _1.status == "cancelled" }.map(&:id)
      @still_to_charge = Payments.on? && @approver && cancelled.any? ? Payments::Charge.still_to_charge(id: cancelled, now: @now).map(&:id).to_set : Set.new
      @chats = Conversation.where(coach_profile_id: lessons.map { _1.coach_profile.id }, person_id: lessons.map(&:payer_id))
                           .index_by { [ _1.coach_profile_id, _1.person_id ] }
    end

    # GET /disagreements/:id/decide and /make_up: where a refused form stands, asked for again.
    def form_page
      flash.keep
      redirect_to admin_disagreements_path
    end

    # GET /disagreements/files/:file_id: opens a photo or PDF either side sent.
    def file
      file = DisagreementFile.where.not(disagreement_id: nil).find(params[:file_id])
      redirect_to Disagreements::Files.link!(file), allow_other_host: true
    rescue Requests::Refused, MediaStore::Unavailable => e
      Rails.error.report(e, handled: true)
      redirect_to admin_disagreements_path, alert: "That file can't be opened right now. Try again soon."
    end

    # POST /disagreements/:id/decide {choice, decision, sent} (Disagreements::Decide)
    def decide
      disagreement = Disagreement.find(params[:id])
      decide = Disagreements::Decide.new(disagreement, choice: params[:choice], decision: params[:decision], by: current_staff, now: Time.current,
                                                       by_hand_cents: params[:by_hand_cents].to_i, by_hand_paid_by: params[:by_hand_paid_by],
                                                       bought_cents: params[:bought_cents].to_i, sent: text_param(:sent))
      decide.call
      subject = disagreement.subject
      noun = disagreement.group_class_place_id ? "place in the class" : "lesson"
      not_charged = Disagreements::ChargeAfterAll.for(subject, now: Time.current).not_charged_line if disagreement.charged?
      what = not_charged ? "the #{noun.split.last} went ahead after all. #{not_charged}" : format(NOTICES.fetch(disagreement.outcome), noun)
      redirect_to admin_disagreements_path, notice: "Decided: #{what} #{told_words(subject)}"
    rescue Refused => e
      @by_hand_cents = decide&.by_hand_cents
      show_again(decided_already(disagreement) || e.message, field: e.field)
    rescue Payments::Unavailable
      show_again(decided_already(disagreement) || "Airwallex can't be reached just now, so nothing is decided yet. Try again in a few minutes.")
    end

    # POST /disagreements/:id/make_up {amount, reason}: HiCoach pays the coach what went back by mistake.
    def make_up
      disagreement = Disagreement.find(params[:id])
      Disagreements::MakeUp.new(disagreement, by: current_staff, now: Time.current).call(amount: text_param(:amount), reason: text_param(:reason))
      redirect_to admin_disagreements_path(anchor: "decided"),
                  notice: "HiCoach paid #{Copy.money(disagreement.made_up_cents)} into #{disagreement.subject.coach_profile.user.name}'s wallet."
    rescue Refused => e
      show_again(e.message, field: e.field)
    end

    # POST /disagreements/:id/refund_again {refund_id}: a refund that didn't go through, of the lesson or class or of a package.
    # Only the one that was pressed, never another that waits too. One sent or settled since the page was opened is found
    # as well, here and below: SendRefund then says that it isn't waiting any more.
    def refund_again
      disagreement = Disagreement.find(params[:id])
      raise Refused, "This page was out of date, so nothing is sent. Check the amount and press again." if params[:refund_id].blank?

      # Not a distance charge's, or what a class didn't cost: those have a row of their own.
      refund = CardRefund.where(id: disagreement.refunds.map(&:id)).or(CardRefund.where(disagreement: disagreement)).find(params[:refund_id])
      Payments::SendRefund.again!(refund, by: current_staff)
      redirect_to admin_disagreements_path, notice: "#{Copy.money(refund.amount_cents)} is being sent back to the #{refund.goes_to} again."
    rescue Refused => e
      redirect_to admin_disagreements_path, **refusal(e)
    end

    # POST /disagreements/months/:refund_id/refund_again: the same for a class the coach cancelled, paid monthly.
    def month_refund_again
      refund = CardRefund.where.not(class_month_id: nil).find(params[:refund_id])
      Payments::SendRefund.again!(refund, by: current_staff)
      redirect_to admin_disagreements_path, notice: "#{Copy.money(refund.amount_cents)} is being sent back to the card again."
    rescue Refused => e
      redirect_to admin_disagreements_path, **refusal(e)
    end

    # POST /disagreements/places/:refund_id/refund_again: the same for what a place in a class didn't cost of money taken
    # early (Payments::ClassCharge).
    def place_refund_again
      refund = CardRefund.joins(:card_payment).merge(CardPayment.for_classes).find(params[:refund_id])
      Payments::SendRefund.again!(refund, by: current_staff)
      redirect_to admin_disagreements_path, notice: "#{Copy.money(refund.amount_cents)} is being sent back to the card again."
    rescue Refused => e
      redirect_to admin_disagreements_path, **refusal(e)
    end

    # POST /disagreements/refunds/:refund_id/by_hand {note, seen, hicoach_paid: "yes" or "no", paid: "84.05"}: any of them, settled
    # another way. Moves no money.
    def by_hand
      refund = CardRefund.find(params[:refund_id])
      Payments::SendRefund.by_hand!(refund, note: text_param(:note), hicoach_paid_cents: hicoach_paid_cents, seen: text_param(:seen),
                                              by: current_staff, now: Time.current)
      redirect_to admin_disagreements_path, notice: "#{Copy.money(refund.amount_cents)} is marked as settled by hand. It won't be sent from here."
    rescue Refused => e
      redirect_to admin_disagreements_path, **refusal(e)
    end

    private

    # "S$80 charged to Lisa Tan's card", for a lesson or a place in a class.
    def charged_words(subject)
      charged = subject.card_payments.select { _1.status == "charged" }.sum(&:charged_cents)
      return "#{Copy.money(charged)} charged to #{subject.payer.name}'s card" if charged.positive?
      if (taken = CardPayment.for_nothing(subject))
        left = taken.left_over_payment
        since = if left.card_refund&.done? then ", and given back"
        elsif left.settled? || left.card_refund&.settled_by_hand? then ", and settled by hand"
        end
        return "#{Copy.money(left.amount_cents)} already taken from #{subject.payer.name}'s card#{since}"
      end
      if subject.is_a?(Lesson)
        paid = Copy.old_app_paid(subject) and return paid.downcase_first
        return "look in the old app for its payment" if subject.cancellation&.in_old_app?

        early = Payments::TakenEarly.payment(subject)
        return Payments::TakenEarly.came_back_line(early, whose: "#{subject.payer.name}'s").downcase_first.chomp(".") if early&.status == "credited"

        return "nothing charged to a card"
      end

      subject.monthly && subject.month_share ? "#{Copy.money(subject.month_share.cents)} of a month paid ahead" : "nothing charged to a card"
    end

    # Pressed again after the answer was lost, or while someone else decided: "Already decided by Sam Staff on Thu 24 Dec
    # 2026, 9:24 am. Gave back 1 h: S$80 to the card (being sent by Airwallex)." nil while it is open.
    def decided_already(disagreement)
      return unless disagreement.reload.decided?

      "Already decided by #{disagreement.decided_by.name} on #{sg_time(disagreement.decided_at)}. #{decided_words(disagreement)}."
    end

    # "HiCoach", "The bank", or "HiCoach S$84.05, the bank S$50", for a refund settled by hand. What HiCoach refunded for the
    # bank's enquiry is said apart: "HiCoach S$7.50, the refund for the bank's enquiry S$5".
    def who_paid(refund)
      return unless (cents = refund.hicoach_paid_cents)
      bank = Payments::Chargeback.bank_paid_cents(refund)
      paid = { "HiCoach" => cents, "the bank" => bank, "the refund for the bank's enquiry" => refund.amount_cents - cents - bank }.select { _2.positive? }
      return paid.keys.first.upcase_first if paid.one?

      paid.map { |who, part| "#{who} #{Copy.money(part)}" }.join(", ")
    end
    helper_method :who_paid

    # What staff say HiCoach paid of a refund settled by hand: nil without an answer.
    def hicoach_paid_cents
      return { "no" => 0 }[params[:hicoach_paid]] unless params[:hicoach_paid] == "yes"

      match = /\A(\d{1,5})(?:\.(\d{1,2}))?\z/.match(text_param(:paid).to_s.strip)
      cents = match ? (match[1].to_i * 100) + match[2].to_s.ljust(2, "0").to_i : 0
      cents.positive? ? cents : raise(Refused, "Write how much HiCoach paid in S$, like 84.05. Nothing was marked.")
    end

    # "Both sides are told.", or "Mia is told. Ann can't read it: the account is closed."
    # For a place a paid month covers, whoever paid the month is told too.
    def told_words(subject)
      month_payer = subject.month_payer if subject.is_a?(GroupClassPlace)
      shut, open = [ subject.payer, month_payer, subject.coach_profile.user ].compact.uniq.partition { Identity::Access.refused?(_1) }
      return "Both sides are told." if shut.empty?

      [ *open.map { "#{Copy.first_name(_1.name)} is told." },
        *shut.map { "#{Copy.first_name(_1.name)} can't read it: the account is #{Identity::Access.shut_how(_1)}." } ].join(" ")
    end

    # Nothing for a decision from before staff said who pays.
    def by_hand_paid_by(disagreement)
      case (off = disagreement.by_hand_coach_cents)
      when nil then ""
      when 0 then " (HiCoach pays it)"
      when disagreement.by_hand_cents then " (off the coach's wallet)"
      else " (#{Copy.money(off)} of it off the coach's wallet)"
      end
    end

    # "Stays as it is", "Charged after all", or "Gave back 30 min: S$40 to the card (sent to the card)".
    def decided_words(disagreement)
      by_hand = "#{Copy.money(disagreement.by_hand_cents)} given back at Airwallex before#{by_hand_paid_by(disagreement)}" if disagreement.by_hand_cents.positive?
      return [ "Stays as it is", by_hand ].compact.join(", ") if disagreement.outcome == "unchanged"
      return "Charged after all" if disagreement.charged?

      refunds = disagreement.subject.card_payments.flat_map(&:earned_refunds).reject(&:over_class_cost?)
      refunds = [ disagreement.failed_refund ].compact if refunds.empty?
      refunds += disagreement.card_refunds
      # A month's refund isn't tied to its class, so where it stands is said only when one didn't go through.
      month = "#{Copy.money(disagreement.refunded_cents)} to the card the month was paid with" if refunds.empty? && disagreement.refunded_cents.positive?
      parts = [ *refunds.map { "#{Copy.money(_1.amount_cents)} to the #{_1.goes_to} (#{_1.standing})" }, month, by_hand,
                ("no longer owed" if disagreement.subject.unpaid_charge&.paid_to == UnpaidCharge::NOBODY),
                ("#{Copy.money(disagreement.lesson.let_go_cents)} no longer owed" if disagreement.lesson&.let_go_cents.to_i.positive?),
                (Copy.credits(disagreement.refunded_credit_minutes) if disagreement.refunded_credit_minutes.positive?) ].compact
      "Gave back #{Copy.duration(disagreement.refunded_minutes)}: #{parts.join(', ')}"
    end
  end
end
