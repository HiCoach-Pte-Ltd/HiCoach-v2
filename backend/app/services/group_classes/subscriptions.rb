module GroupClasses
  # What has to happen on time for students who pay monthly for a weekly class (spec, "Monthly
  # subscriptions", Joshua, 11 Dec 2026). ClassPaymentsJob runs it every 5 minutes:
  #
  # - A subscription that was stopped ends after the last day paid for.
  # - On the 1st, each student is charged for the month (PayMonth). One whose card is declined, or
  #   whose bank wants to approve it, is told at once (class_month_unpaid) and can pay on a page of
  #   its own; if it still isn't paid at ClassMonth#pay_by, they lose their place (class_month_lost).
  # - Once a class is over the coach receives each student's share of it (class_month), whether or not
  #   the student came and whatever the weather did.
  # - A class the coach cancelled comes off the student's next month (PayMonth.open). With no next month
  #   it goes back to the card.
  # - A student whose account is switched off isn't charged (Identity::Access.check_payer!). They left
  #   the class when it was switched off; one who didn't leaves here the same way (SwitchedOff::Close).
  #
  # What Airwallex can't be reached for is left for the next run.
  class Subscriptions
    # Marks the shares of cancelled classes as the students' again: all but for weather, which is
    # their own risk. Returns { payer id => cents } for what they have paid. Run it inside the coach's lock.
    def self.give_back(classes, reason:, now:)
      return {} if reason == "weather"

      shares = ClassMonthShare.kept.where(group_class: classes)
      ids = shares.ids
      shares.update_all(status: "back", updated_at: now)
      ClassMonthShare.of_paid_months.where(id: ids).group("class_months.payer_id").sum(:cents)
    end

    # A student stops paying monthly: they keep their place up to the end of the month they have paid
    # for, and the places after that are given up. With no month paid for, they leave now. Returns the
    # last day, or nil when they have left. Run it inside the coach's lock.
    def self.stop(member, now:)
      month = now.in_time_zone.to_date.beginning_of_month
      months = ClassMonth.where(group_class_series_id: member.group_class_series_id, learner_id: member.learner_id)
      last_day = month.end_of_month if months.paid.exists?(month: month)
      months.open.find_each { PayMonth.fail!(_1, "stopped") }
      places_after(member, last_day, now).each { _1.update!(status: "cancelled", cancelled_at: now) }
      last_day ? member.update!(leaves_on: last_day) : member.update!(status: "cancelled", cancelled_at: now)
      last_day
    end

    # The places a student still has in a weekly class after a day, or from now on.
    def self.places_after(member, day, now)
      from = day ? day.next_day.in_time_zone : now
      GroupClassPlace.confirmed.where(learner_id: member.learner_id).joins(:group_class)
                     .where(group_classes: { group_class_series_id: member.group_class_series_id, status: "open" })
                     .where("group_classes.starts_at > ?", [ from, now ].max).to_a
    end

    def initialize(now:)
      @now = now
      @today = now.in_time_zone.to_date
    end

    def call
      end_stopped
      settle_open
      charge_the_month
      lose_unpaid
      earn
      send_back
    end

    private

    def end_stopped
      GroupClassMember.confirmed.where(leaves_on: ...@today).find_each { _1.update!(status: "cancelled", cancelled_at: @now) }
    end

    # Payments left unfinished: the student closed the page after their bank approved, or an answer
    # never arrived. One nobody finished joining with is given up after 15 minutes of nothing.
    def settle_open
      ClassMonth.open.where.not(intent_id: nil).find_each do |month|
        trying("month #{month.id} not settled") { PayMonth.settle(month, now: @now) }
      end
      ClassMonth.open.where(joining: true, updated_at: ..(@now - CardHoldsJob::LEFT_BEHIND_AFTER)).find_each do |month|
        locked(month) { PayMonth.fail!(month, "abandoned") if month.reload.open? }
      end
    end

    def charge_the_month
      to_open.each { |member| open(member) }
      ClassMonth.where(status: "starting", joining: false).includes(:payer).find_each do |month|
        # Got past the switching off: they leave the class now, as they would have then.
        next SwitchedOff::Close.new(month.payer, now: @now).call if Identity::Access.refused?(month.payer)

        trying("month #{month.id} not charged for yet") { PayMonth.new(month, now: @now).call }
        tell_unpaid(month) if month.status == "unpaid"
      end
    end

    # Everyone paying monthly with no payment for this month. A payer who was never set up to pay by
    # card is left alone: they joined before payments were on.
    def to_open
      has_one = ClassMonth.where(month: @today.beginning_of_month).where.not(status: "failed")
                          .where("class_months.group_class_series_id = group_class_members.group_class_series_id " \
                                 "AND class_months.learner_id = group_class_members.learner_id")
      GroupClassMember.monthly.where(leaves_on: nil).joins(:group_class_series).where(group_class_series: { status: "active" })
                      .where.not(group_class_series: { monthly_price_cents: nil }).where(has_one.arel.exists.not)
                      .includes(:learner, :payer, group_class_series: :coach_profile).select { _1.payer.airwallex_customer_id }
    end

    def open(member)
      series = member.group_class_series
      CoachLock.with(series.coach_profile) do
        next unless member.reload.status == "confirmed" && member.leaves_on.nil?

        PayMonth.open(series, learner: member.learner, payer: member.payer, joining: false, now: @now)
      end
    end

    def lose_unpaid
      ClassMonth.where(status: "unpaid").includes(:payer, :learner, shares: :group_class).find_each do |month|
        by = month.pay_by
        next if by && @now < by

        locked(month) { lose(month, told: !by.nil?) if month.reload.status == "unpaid" }
      end
    end

    # told: false when the coach has cancelled every class of the month, so there is nothing to pay or lose.
    def lose(month, told:)
      data = about(month)
      PayMonth.fail!(month, "not_paid")
      return unless told

      member = month.group_class_series.members.confirmed.find_by(learner: month.learner) or return
      self.class.places_after(member, nil, @now).each { _1.update!(status: "cancelled", cancelled_at: @now, cancelled_reason: "card") }
      member.update!(status: "cancelled", cancelled_at: @now)
      [ month.payer, month.coach_profile.user ].each { Notify.record(user: _1, kind: "class_month_lost", data: data) }
    end

    def tell_unpaid(month)
      by = month.pay_by or return
      Notify.record(user: month.payer, kind: "class_month_unpaid",
                    data: about(month).merge(amount_cents: month.amount_cents, pay_by: by.in_time_zone.iso8601, reason: month.failure_code))
    end

    def about(month)
      first = month.first_class || month.group_class_series.class_to_show(@now)
      { group_class_id: first.id, class_month_id: month.id, title: first.shown_title, starts_at: first.starts_at.in_time_zone.iso8601,
        month: month.month.iso8601, learner_name: month.learner.name, payer_name: month.payer.name,
        coach_name: month.coach_profile.user.name }
    end

    def earn
      over = GroupClass.where(ends_at: ..@now).where("group_classes.status = 'open' OR group_classes.cancelled_reason = 'weather'")
      ClassMonthShare.kept.of_paid_months.where(group_class: over).find_each do |share|
        share.with_lock do
          next unless share.status == "kept"

          if share.coach_cents.positive?
            CoachEarning.create!(coach_profile: share.group_class.coach_profile, group_class_place: share.group_class_place,
                                 source: "class_month", amount_cents: share.coach_cents, earned_at: @now)
          end
          share.update!(status: "earned")
        end
      end
    end

    def send_back
      waiting = ClassMonthShare.waiting_back.includes(class_month: %i[group_class_series learner payer]).group_by do |share|
        [ share.class_month.group_class_series, share.class_month.learner, share.class_month.payer ]
      end
      waiting.each do |(series, learner, payer), shares|
        next if Monthly.next_month?(series, learner, @now)

        CoachLock.with(series.coach_profile) { refund(series, learner, payer, shares.map(&:id)) }
      end
      CardRefundsJob.perform_later if CardRefund.where(status: "starting").where.not(class_month_id: nil).exists?
    end

    # Back to the card from the student's payments for this class, the latest first: a month that
    # earlier shares came off was charged less than its classes cost.
    def refund(series, learner, payer, ids)
      shares = ClassMonthShare.waiting_back.where(id: ids)
      left = shares.sum(:cents)
      ClassMonthShare.where(id: shares.ids).update_all(refunded_at: @now, updated_at: @now)
      ClassMonth.paid.where(group_class_series: series, learner: learner, payer: payer).where.not(intent_id: nil).order(month: :desc).each do |month|
        cents = [ left, month.amount_cents - month.card_refunds.sum(:amount_cents) ].min
        month.card_refunds.create!(amount_cents: cents) if cents.positive?
        left -= [ cents, 0 ].max
      end
    end

    def locked(month, &) = CoachLock.with(month.coach_profile, &)

    def trying(what)
      yield
    rescue Payments::Unavailable => e
      Rails.logger.warn("Subscriptions: #{what}: #{e.message}")
      nil
    end
  end
end
