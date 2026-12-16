module GroupClasses
  # Runs out the months of weekly classes that students paid for before monthly payments were taken
  # out (spec, "Paying": classes are paid one at a time; "Monthly subscriptions" is what was built).
  # No new month is taken. ClassPaymentsJob runs it every 5 minutes:
  #
  # - A month already paid runs to its end: the place is the student's, and once a class is over the
  #   coach receives the student's share of it (class_month), whether or not the student came and
  #   whatever the weather did.
  # - A class the coach cancelled goes back to the student's card.
  # - A month that was still to be paid is dropped, with nothing taken.
  # - From then on the student keeps the place and pays for each class, like everyone else: a place
  #   that no paid month covers is held and charged as any other (to_per_class).
  # - Someone who cancelled the entire series leaves after the last day paid for.
  #
  # What Airwallex can't be reached for is left for the next run.
  #
  # shortcut: runs out what existed at the change, delete with the class_months tables once no paid
  # month has a class to come and no share waits to go back.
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

    # A student with a paid month cancels the entire series: they keep their place up to the end of the month they have paid
    # for, and the places after that are given up, each as any place is (LateCancel): one the month
    # doesn't cover is paid for each class, so giving it up late costs. With no month paid for, they
    # leave now. Returns the last day, or nil when they have left. Run it inside the coach's lock.
    def self.stop(member, now:)
      month = now.in_time_zone.to_date.beginning_of_month
      months = ClassMonth.where(group_class_series_id: member.group_class_series_id, learner_id: member.learner_id)
      last_day = month.end_of_month if months.paid.exists?(month: month)
      months.open.find_each { PayMonth.fail!(_1, "stopped") }
      places_after(member, last_day, now).each { LateCancel.give_up(_1, now: now) }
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
      drop_unpaid
      to_per_class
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

    # A month taken on the 1st that wasn't paid: nothing is taken for it now, and its payment is let go.
    def drop_unpaid
      ClassMonth.open.where(joining: false).find_each do |month|
        locked(month) { PayMonth.fail!(month, "monthly_ended") if month.reload.open? }
      end
    end

    # A place that no paid month covers is paid for as any other, so ClassPaymentsJob holds and charges
    # it. Once their paid month is over the student is in the class like everyone else.
    def to_per_class
      covered = ClassMonthShare.of_paid_months.where("class_month_shares.group_class_id = group_class_places.group_class_id " \
                                                     "AND class_months.learner_id = group_class_places.learner_id")
      GroupClassPlace.confirmed.where(monthly: true).where(covered.arel.exists.not)
                     .where(group_class_id: GroupClass.where(status: "open").where("starts_at > ?", @now).select(:id))
                     .update_all(monthly: false, updated_at: @now)
      paid = ClassMonth.paid.where(month: @today.beginning_of_month..)
                       .where("class_months.group_class_series_id = group_class_members.group_class_series_id " \
                              "AND class_months.learner_id = group_class_members.learner_id")
      GroupClassMember.monthly.where(leaves_on: nil).where(paid.arel.exists.not).update_all(pays_monthly: false, updated_at: @now)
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
