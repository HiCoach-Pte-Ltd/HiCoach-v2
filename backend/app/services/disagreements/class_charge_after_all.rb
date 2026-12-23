module Disagreements
  # HiCoach decides for the coach about a student's place in a group class: they did show up, though the report had been
  # agreed or left unanswered. The place is paid for after all: ClassPaymentsJob charges it within 5 minutes of the
  # class's end, and a card that says no leaves it unpaid, as a lesson's does (ChargeAfterAll). Nobody else in the class is
  # charged again (GroupClasses::Settle).
  #
  # A place a paid month covered: its money stays with the coach while it hasn't gone back to the card yet. Once it has, the
  # same amount is charged to the parent who got it back.
  class ClassChargeAfterAll < ChargeAfterAll
    def open? = @lesson.missed_by_coach? && @lesson.group_class.status == "open" && cents.positive?

    # "Charge it after all: S$50 to Lisa's card"
    def label
      return "Charge it after all: #{payer_name} doesn't get #{Copy.money(cents)} of the month back" if share && !gone_back?

      "Charge it after all: #{Copy.money(cents)} to #{payer_name}'s card"
    end

    # Call it inside CoachLock, with the disagreement locked. Raises Admin::Refused.
    def call(disagreement)
      raise Admin::Refused, "Only a place that isn't charged because the coach didn't show up can be charged after all." unless open?
      raise Admin::Refused, "#{payer_name}'s payment for the month is disputed with the bank, or a refund of it didn't go through. Settle that first." if share && month_in_doubt?

      pay_again(disagreement) if share
      @lesson.no_show_report.update!(status: "overruled")
      # The place's money is taken as if the class had just ended.
      @lesson.group_class.update!(settled_at: nil)
    end

    private

    def share = @share ||= (@lesson.paid_month_share if @lesson.monthly)
    def payer_name = Copy.first_name((share&.class_month || @lesson).payer.name)
    def cents = @cents ||= share ? share.cents : GroupClasses::Price.final_cents(@lesson.group_class)
    def gone_back? = share.status == "back" && (share.refunded_at || share.taken_off_id).present?

    def month_in_doubt?
      months = ClassMonth.where(share.class_month.slice(:group_class_series_id, :learner_id, :payer_id))
      CardDispute.where(class_month: months).any?(&:with_bank?) || CardRefund.failed.exists?(class_month: months)
    end

    def pay_again(disagreement)
      return share.update!(status: "kept") unless gone_back?

      disagreement.update!(charge_cents: share.cents)
      @lesson.update_columns(monthly: false, payer_id: share.class_month.payer_id, updated_at: @now)
    end
  end
end
