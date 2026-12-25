module Disagreements
  # HiCoach decides for the coach about a student's place in a group class: they did show up, though the report had been
  # agreed or left unanswered. The place is paid for after all: ClassPaymentsJob charges it within 5 minutes of the
  # class's end, and a card that says no leaves it unpaid, as a lesson's does (ChargeAfterAll). A class that is settled stays
  # so, and only this place is charged (GroupClassPlace.to_charge_after_all): someone nobody could charge then may have
  # saved a card since.
  #
  # A place a paid month covered: its money stays with the coach while it hasn't gone back to the card yet. Once it has, the
  # same amount is charged to the parent who got it back.
  #
  # When a student had reported during the class that weather stopped it, nobody was asked about that any more
  # (NoShows::Answer). It counts now, as one the coach never answers does: only the time played is charged. The others
  # aren't told, because they still pay nothing (waits for Joshua, M244, second part).
  class ClassChargeAfterAll < ChargeAfterAll
    # Only where this student's own report was accepted: the others in the class were told that they pay nothing. Whether
    # they pay after all as well waits for Joshua (M244).
    def open? = @lesson.status == "confirmed" && (@lesson.no_show_report&.accepted? || false) && @lesson.group_class.status == "open" && cents.positive?

    # "Charge it after all: S$50 to Lisa's card"
    def label
      return "Charge it after all: #{payer_name} doesn't get #{Copy.money(cents)} of the month back" if share && !gone_back?

      when_off = if not_charged_cents.nil? then ""
      elsif Identity::Access.closed?(payer) then ", but the card of a closed account can't be charged"
      else " once the account is on again"
      end
      part = ", for the #{Copy.duration(played)} played before weather stopped it" if rain && !share
      return "Charge it after all: #{Copy.money(cents)}, from the #{Copy.money(here.taken_cents)} already taken from #{payer_name}'s card#{when_off}#{part}" if here && !share

      "Charge it after all: #{Copy.money(cents)} to #{payer_name}'s card#{when_off}#{part}"
    end

    # A class takes no credit, so it is all of the place's price; nothing while the month's money stays with the coach.
    def not_charged_cents
      return unless Payments.on? && Identity::Access.refused?(payer) && (share.nil? || gone_back?)

      (@lesson.charged_after_all? ? GroupClasses::Price.place_cents(@lesson) : cents).nonzero?
    end

    # Call it inside CoachLock, with the disagreement locked. Raises Admin::Refused.
    def call(disagreement)
      raise Admin::Refused, "Only a place that isn't charged because the coach didn't show up can be charged after all." unless open?
      raise Admin::Refused, "#{payer_name}'s payment for the month is disputed with the bank, or a refund of it didn't go through. Settle that first." if share && month_in_doubt?

      pay_again(disagreement) if share
      @lesson.group_class.update!(weather_stopped_at: rain.stopped_at, weather_played_minutes: played) if rain
      @lesson.no_show_report.update!(status: "overruled")
      Payments::StillHere.use(@lesson, now: @now) unless share
    end

    private

    def share = @share ||= (@lesson.paid_month_share if @lesson.monthly)
    def payer = (share&.class_month || @lesson).payer
    def cents = @cents ||= share ? share.cents : GroupClasses::Price.final_cents(@lesson.group_class, played)

    # The report that weather stopped the class partway which nobody was asked about any more, or nil.
    def rain
      return @rain if defined?(@rain)

      group_class = @lesson.group_class
      closed = StudentWeatherReport.where(group_class_place: group_class.places, status: "closed").where.not(stopped_at: nil).order(:reported_at)
      @rain = (closed.find(&:closed_by_no_show?) unless group_class.weather_stopped_at)
    end

    def played = rain ? GroupClasses::WeatherStop.new(@lesson.group_class, now: @now).played_minutes(rain) : @lesson.group_class.weather_played_minutes
    def gone_back? = share.status == "back" && (share.refunded_at || share.taken_off_id).present?

    # A refund that failed and that staff have settled by hand is over: the money is back with whoever paid.
    def month_in_doubt?
      months = ClassMonth.where(share.class_month.slice(:group_class_series_id, :learner_id, :payer_id))
      CardDispute.where(class_month: months).any?(&:with_bank?) || CardRefund.waiting_for_staff.exists?(class_month: months)
    end

    def pay_again(disagreement)
      return share.update!(status: "kept") unless gone_back?

      disagreement.update!(charge_cents: share.cents)
      @lesson.update_columns(monthly: false, payer_id: share.class_month.payer_id, updated_at: @now)
    end
  end
end
