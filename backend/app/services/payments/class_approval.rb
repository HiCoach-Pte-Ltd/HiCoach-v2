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
    LET_GO = "Nothing is taken: what your bank approved is let go within a few minutes.".freeze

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
      @amount_cents ||= reason == :unpaid ? @lesson.unpaid_charge.amount_cents : GroupClasses::Price.most_for(occasion, @lesson.learner_id)
    end

    # A place they have whose hold is waiting for their bank: approve by this time or it is given up.
    def approve_by
      waiting = @lesson.card_payments.find_by(status: "needs_action") if reason == :hold
      ClassHold.approve_by(occasion, waiting) if waiting
    end

    # Money taken early can pay for this place all the same (TakenEarly).
    def nothing_line = early_line || super
    def approved_line(payment) = early_line || super

    # Someone joining has no place until every place they join with is approved, and the class can fill up meanwhile.
    # They have until finish_by, or until the class starts. Past it, until ClassPaymentsJob has let them go, no time is said.
    def deadline_line
      # Let go since the page began to read: there is nothing to say.
      return super unless reason == :join && (places = joining.to_a).any?

      by = [ GroupClasses::Join.finish_by(places), occasion.starts_at ].min
      by = (Copy.until_time(by, asked_at: @now) if by > @now)
      if places.many?
        return "You have the places once you have approved them all. They aren't kept for you until then." \
               "#{" Approve them all by #{by}, or you don't get the places." if by}"
      end

      "You have the place once you approve it. It isn't kept for you until then.#{" Approve it by #{by}, or you don't get the place." if by}"
    end

    def gone_line = ("#{Family.first_name(learner_name, @user)} has no place in this class any more." if @lesson.status == "cancelled")

    # Joins the class when this was the last payment joining waited for. Refused as joining is
    # (class_full, class_closed) when the class filled up or closed meanwhile; the money is let go, and it says so.
    def finish(intent_id)
      payment = super
      join(payment) if @lesson.reload.status == "paying"
      payment
    end

    # Another place this login is joining the class with, whose payment isn't held yet.
    def next_place = joining.order(:created_at, :id).find { !_1.held? }

    private

    # Every place this login is joining the class with, held already or not.
    def joining = occasion.places.paying.where(payer: @user)

    # Money that was taken already where it was only to be held goes back another way (TakenEarly).
    def join(payment)
      GroupClasses::Join.finish(occasion, @user, now: @now)
    rescue ::Requests::Refused => e
      raise if payment.taken_early_at

      raise ::Requests::Refused.new(e.code, "#{e.message} #{LET_GO}")
    end

    def called_off? = occasion.reload.status == "cancelled" && !@lesson.to_pay?
    def paid_for = { group_class_place: @lesson }

    def early_line
      taken = TakenEarly.waiting(@lesson) or return

      TakenEarly.class_line(taken.charged_cents)
    end

    def find_reason
      return nil unless Payments.on? && allowed?
      return nil if @lesson.card_payments.exists?(status: %w[held charged])

      taken = LeftOverPayment.taken_for(@lesson)
      return nil if taken && !taken.settled? && !owed_beside?(taken)
      return :unpaid if @lesson.unpaid_charge && !@lesson.unpaid_charge.paid?
      return nil if taken
      return nil unless ClassHold.due?(occasion, @now) && occasion.status == "open" && !@lesson.monthly

      { "paying" => :join, "confirmed" => :hold }[@lesson.status]
    end
  end
end
