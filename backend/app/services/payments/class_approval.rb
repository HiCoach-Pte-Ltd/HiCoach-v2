module Payments
  # The student pays for a place in a group class while they are there, so their bank can approve it
  # with them: what Approval does for a lesson.
  #
  # reason:
  # - :join   joining a class within 6 days, whose hold the bank wants to approve first
  #           (GroupClasses::Join); approving it joins the class.
  # - :hold   a place they have, within 6 days of the class, that has no hold yet;
  # - :unpaid a class that went ahead and is still unpaid, which the approval pays.
  class ClassApproval < Approval
    # The places in classes they have; one still being joined is approved on the way to joining (next_place).
    def self.waiting(user, now:)
      places = GroupClassPlace.confirmed.where(payer: user, id: CardPayment.where(status: "needs_action").select(:group_class_place_id))
      places.includes(:learner, group_class: { coach_profile: :user }).map { new(_1, user, now: now) }
            .select(&:reason).sort_by { _1.occasion.starts_at }
    end

    def noun = "class"
    def occasion = @lesson.group_class
    def learner_name = @lesson.learner.name
    def allowed? = !@user.nil? && mine?
    # Only a lesson's coach is asked about a hold lost close to it (LostHold).
    def hold_lost? = false

    def amount_cents
      @amount_cents ||= reason == :unpaid ? @lesson.unpaid_charge.amount_cents : GroupClasses::Price.most_cents(occasion)
    end

    # A place they have whose hold is waiting for their bank: approve by this time or it is given up.
    def approve_by
      ClassHold.deadline(occasion) if reason == :hold && @lesson.card_payments.exists?(status: "needs_action")
    end

    # In place of the payment. Its money can have been taken though it was only to be held (LeftOverPayment.of_place).
    def nothing_line = taken_line || early_line || super
    def approved_line(payment) = early_line || super

    # Joins the class when this was the last payment joining waited for. Refused as joining is
    # (class_full, class_closed) when the class filled up or closed meanwhile.
    def finish(intent_id)
      payment = super
      GroupClasses::Join.finish(occasion, @user, now: @now) if @lesson.reload.status == "paying"
      payment
    end

    # Another place this login is joining the class with, whose payment isn't held yet.
    def next_place = occasion.places.paying.where(payer: @user).order(:created_at, :id).find { !_1.held? }

    private

    def paid_for = { group_class_place: @lesson }

    # Money taken early that pays for this place (TakenEarly).
    def early_line
      taken = TakenEarly.waiting(@lesson) or return

      "#{Copy.money(taken.charged_cents)} was already taken from your card. It pays for this class. When the class ends, what the class doesn't cost goes back to your card."
    end

    def taken_line
      taken = LeftOverPayment.open.of_place(@lesson) or return

      "#{Copy.money(taken.amount_cents)} was taken from your card for this class. It was only meant to be held. " \
        "HiCoach is sorting it out, so there is nothing to approve here."
    end

    def not_waiting(code)
      line = taken_line or return super

      raise ::Requests::Refused.new("money_taken", line)
    end

    def find_reason
      return nil unless Payments.on? && allowed?
      return nil if @lesson.card_payments.exists?(status: %w[held charged]) || LeftOverPayment.of_place(@lesson)
      return :unpaid if @lesson.unpaid_charge && !@lesson.unpaid_charge.paid?
      return nil unless ClassHold.due?(occasion, @now) && occasion.status == "open" && !@lesson.monthly

      { "paying" => :join, "confirmed" => :hold }[@lesson.status]
    end
  end
end
