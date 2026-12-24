module Payments
  # The page where a student pays for a month of a weekly class while they are there (spec, "Monthly
  # subscriptions", Joshua, 11 Dec 2026): the bank wants to approve it, or the payment on the 1st
  # didn't go through. What Approval does for a lesson, except that the money is taken at once
  # (GroupClasses::PayMonth), because the month is paid for before its classes.
  class MonthApproval
    include PageBand

    attr_reader :month

    def initialize(month, user, now:)
      @month = month
      @user = user
      @now = now
    end

    def noun = "class"
    def occasion = @occasion ||= @month.group_class_series.class_to_show(@now)
    def learner_name = @month.learner.name
    def amount_cents = @month.amount_cents
    def allowed? = !@user.nil? && @month.payer_id == @user.id
    def hold_lost? = false

    # :join while joining waits for it, :month for one that wasn't paid on the 1st; nil otherwise.
    def reason
      return unless Payments.on? && allowed? && @month.open?

      @month.joining ? :join : (:month if @month.status == "unpaid")
    end

    def approve_by = (@month.pay_by if reason == :month)

    # The page's words, so the view works none out.
    def title = "Pay for #{@month.name}"
    def when_line = "Every #{@month.group_class_series.weekday_name}, #{Copy.time(occasion.starts_at)}"
    def button_label = "Enter card details"
    def money_line = "Pay here, and your bank can approve the payment with you. #{line}"
    def deadline_line = ("Pay it by #{Copy.day_time(approve_by)}, or the place is given up." if approve_by)

    def nothing_line = { "paid" => "#{@month.name} is paid for.", "failed" => "#{@month.name} can't be paid for any more." }.fetch(@month.status) { super }

    # "S$108 for the 3 classes left in December is taken from your card."
    def line
      classes = @month.shares.size
      what = @month.joining ? "the #{classes == 1 ? 'class' : "#{classes} classes"} left in #{@month.name}" : @month.name
      "#{Copy.money(amount_cents)} for #{what} is taken from your card."
    end

    def start(shown_cents: nil)
      refuse("nothing_to_approve") unless reason
      check_shown!(shown_cents)
      refuse("card_needed") unless @user.airwallex_customer_id

      GroupClasses::PayMonth.new(@month, now: @now).start
    end

    # Airwallex is asked, the money taken and the place given or kept. Raises Requests::Refused
    # (payment_not_approved, card_not_singapore, class_full, class_closed) or Unavailable.
    def finish(intent_id)
      refuse("payment_not_approved") unless intent_id.present? && @month.intent_id == intent_id.to_s

      GroupClasses::PayMonth.settle(@month, now: @now)
      return @month if @month.paid?

      code = @month.failure_code
      refuse([ *GroupClasses::PayMonth::GONE, GroupClasses::PayMonth::NOT_SINGAPORE ].include?(code) ? code : "payment_not_approved")
    end

    # Another child's month this login is joining the class with and hasn't paid.
    def next_month
      ClassMonth.open.where(group_class_series_id: @month.group_class_series_id, payer: @user, joining: true).order(:created_at, :id).first
    end

    private

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
