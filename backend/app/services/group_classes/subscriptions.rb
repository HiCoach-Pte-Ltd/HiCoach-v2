module GroupClasses
  # Runs out the months of weekly classes that students paid for before monthly payments were taken
  # out (spec, "Paying": classes are paid one at a time; "Monthly subscriptions" is what was built).
  # No new month is taken. ClassPaymentsJob runs it every 5 minutes:
  #
  # - A month already paid runs to its end: the place is the student's, and once a class is over the
  #   coach receives the student's share of it (class_month), whether or not the student came and
  #   whatever the weather did.
  # - A class the coach cancelled, or didn't show up for (NoShows), goes back to the student's card.
  # - A month that was still to be paid is dropped, with nothing taken.
  # - From then on the student keeps the place and pays for each class, like everyone else: a place
  #   that no paid month covers is held and charged as any other (to_per_class). The payer is told once,
  #   3 days before the first of those holds (tell_before_first_hold).
  # - Someone who cancelled the entire series leaves after the last day paid for.
  #
  # What Airwallex can't be reached for is left for the next run. So is a month, a share or a student that fails for a
  # reason nobody expected, which is reported; the rest still go on.
  #
  # shortcut: runs out what existed at the change, delete with the class_months tables once no paid
  # month has a class to come and no share waits to go back.
  class Subscriptions
    # How long before the first hold its payer is told: time to give the class up before anything is held.
    TOLD_BEFORE_HOLD = 3.days

    # Marks the shares of cancelled classes as the students' again: all but for weather, which is
    # their own risk. Returns { payer id => cents } for what they have paid. Run it inside the coach's lock.
    def self.give_back(classes, reason:, now:)
      return {} if reason == "weather"

      shares = ClassMonthShare.kept.where(group_class: classes)
      ids = shares.ids
      shares.update_all(status: "back", updated_at: now)
      ClassMonthShare.of_paid_months.where(id: ids).group("class_months.payer_id").sum(:cents)
    end

    # The same for one student whose report that the coach didn't show up is accepted (NoShows::Answer).
    def self.give_back_missed(place, now:)
      share = ClassMonthShare.kept.of_paid_months.where(group_class: place.group_class, class_months: { learner_id: place.learner_id })
      ClassMonthShare.where(id: share.ids).update_all(status: "back", updated_at: now) if place.monthly
    end

    # Sends this much back to the card from the paid ones of these months, the latest first. Run it inside the coach's lock.
    def self.to_card(months, cents)
      months.paid.where.not(intent_id: nil).order(month: :desc).each do |month|
        part = [ cents, month.amount_cents - month.card_refunds.sum(:amount_cents) ].min
        next unless part.positive?

        month.card_refunds.create!(amount_cents: part)
        cents -= part
      end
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
      @left = [] # months that failed in this run: nothing more is done with them, or with their student's places
      @untold = Set.new
    end

    # Whether the payer of this place should have been told of its hold in this run and wasn't: nothing is held before that.
    def untold?(place) = @untold.include?([ place.group_class.group_class_series_id, place.learner_id ])

    def call
      end_stopped
      settle_open
      drop_unpaid
      to_per_class
      earn
      send_back
    end

    # Tells whoever pays for a weekly class, once for each student in it, that a class comes which the month
    # paid for doesn't cover: what is held for it, and when (class_month_ending; spec, "Small choices Joshua
    # left to Claude", 17). ClassPaymentsJob runs it before it places the holds, so the notice is first even
    # when the job is late.
    def tell_before_first_hold
      # Someone who left after that month and joined again joined as anyone does (cancelled_at stays).
      paid = ClassMonth.paid.where("class_months.group_class_series_id = group_class_members.group_class_series_id " \
                                   "AND class_months.learner_id = group_class_members.learner_id " \
                                   "AND class_months.paid_at > COALESCE(group_class_members.cancelled_at, '-infinity')")
      GroupClassMember.confirmed.where(paid.arel.exists).includes(:payer, group_class_series: { coach_profile: :user }).find_each do |member|
        next if first_to_hold(member).nil? || told_of_hold?(member)
        next if member.payer.airwallex_customer_id.nil? || Identity::Access.refused_now?(member.payer)

        CoachLock.with(member.group_class_series.coach_profile) do
          place = first_to_hold(member.reload)
          tell_of_hold(member, place) if place && !told_of_hold?(member)
        end
      rescue StandardError => e
        @untold << [ member.group_class_series_id, member.learner_id ]
        Rails.error.report(e, handled: true, context: { not_told_of_first_hold: "User #{member.payer_id}" })
      end
    end

    private

    # The next place no paid month covers, once its hold is TOLD_BEFORE_HOLD away or less, that isn't held.
    # Only one the payer of the weekly class pays for: a week the other parent added isn't theirs. None once
    # they have paid for a class singly since that month, or have one held: they pay for each class already.
    def first_to_hold(member)
      return if pays_for_each?(member)

      last = @now + Lessons::Payment::HOLD_DAYS_BEFORE.days + TOLD_BEFORE_HOLD
      GroupClassPlace.confirmed.where(monthly: false, learner_id: member.learner_id, payer_id: member.payer_id)
                     .where.not(id: CardPayment.where(status: "held").for_classes.select(:group_class_place_id)).joins(:group_class)
                     .where(group_classes: { group_class_series_id: member.group_class_series_id, status: "open", starts_at: @now..last })
                     .order("group_classes.starts_at").first
    end

    def pays_for_each?(member)
      paid_at = ClassMonth.paid.where(group_class_series_id: member.group_class_series_id, learner_id: member.learner_id).maximum(:paid_at)
      CardPayment.where(payer_id: member.payer_id, status: %w[held charged]).where("card_payments.created_at > ?", paid_at)
                 .joins(group_class_place: :group_class)
                 .exists?(group_class_places: { learner_id: member.learner_id }, group_classes: { group_class_series_id: member.group_class_series_id })
    end

    def told_of_hold?(member)
      Notification.where(user_id: member.payer_id, kind: "class_month_ending")
                  .where("data->>'group_class_series_id' = ? AND data->>'learner_id' = ?", member.group_class_series_id, member.learner_id).exists?
    end

    # hold_on: the day it is held, or nil when that is now.
    def tell_of_hold(member, place)
      group_class = place.group_class
      hold_at = (group_class.starts_at - Lessons::Payment::HOLD_DAYS_BEFORE.days unless Payments::ClassHold.due?(group_class, @now))
      Notify.record(user: member.payer, kind: "class_month_ending",
                    data: GroupClasses.place_data(place).merge(
                      group_class_series_id: member.group_class_series_id, learner_id: member.learner_id,
                      coach_name: group_class.coach_profile.user.name, amount_cents: Price.most_cents(group_class),
                      hold_on: hold_at&.in_time_zone&.to_date&.iso8601
                    ))
    end

    def end_stopped
      GroupClassMember.confirmed.where(leaves_on: ...@today).find_each do |member|
        member.update!(status: "cancelled", cancelled_at: @now)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { stopped_member_not_ended: "User #{member.payer_id}" })
      end
    end

    # Payments left unfinished: the student closed the page after their bank approved, or an answer
    # never arrived. One nobody finished joining with is given up after 15 minutes of nothing.
    def settle_open
      ClassMonth.open.where.not(intent_id: nil).find_each do |month|
        trying("month #{month.id} not settled") { PayMonth.settle(month, now: @now) }
      rescue StandardError => e
        leave(month, e)
      end
      ClassMonth.open.where(joining: true, updated_at: ..(@now - CardHoldsJob::LEFT_BEHIND_AFTER)).where.not(id: @left.map(&:id)).find_each do |month|
        locked(month) { PayMonth.fail!(month, "abandoned") if month.reload.open? }
      rescue StandardError => e
        leave(month, e)
      end
    end

    # A month taken on the 1st that wasn't paid: nothing is taken for it now, and its payment is let go.
    def drop_unpaid
      ClassMonth.open.where(joining: false).where.not(id: @left.map(&:id)).find_each do |month|
        locked(month) { PayMonth.fail!(month, "monthly_ended") if month.reload.open? }
      rescue StandardError => e
        leave(month, e)
      end
    end

    # A place that no paid month covers is paid for as any other, so ClassPaymentsJob holds and charges
    # it. Once their paid month is over the student is in the class like everyone else.
    # Not a student whose month failed in this run: whether they paid for it isn't known.
    def to_per_class
      unsure = @left.map(&:learner_id)
      covered = ClassMonthShare.of_paid_months.where("class_month_shares.group_class_id = group_class_places.group_class_id " \
                                                     "AND class_months.learner_id = group_class_places.learner_id")
      GroupClassPlace.confirmed.where(monthly: true).where.not(learner_id: unsure).where(covered.arel.exists.not)
                     .where(group_class_id: GroupClass.where(status: "open").where("starts_at > ?", @now).select(:id))
                     .update_all(monthly: false, updated_at: @now)
      paid = ClassMonth.paid.where(month: @today.beginning_of_month..)
                       .where("class_months.group_class_series_id = group_class_members.group_class_series_id " \
                              "AND class_months.learner_id = group_class_members.learner_id")
      GroupClassMember.monthly.where(leaves_on: nil).where.not(learner_id: unsure).where(paid.arel.exists.not).update_all(pays_monthly: false, updated_at: @now)
    end

    def earn
      over = GroupClass.where(ends_at: ..@now).where("group_classes.status = 'open' OR group_classes.cancelled_reason = 'weather'")
      ClassMonthShare.kept.of_paid_months.where(group_class: over).where(no_show_waits.arel.exists.not).find_each do |share|
        share.with_lock do
          next unless share.status == "kept"

          # The child's place now: the other parent can have taken back a week the payer of the month gave up. A report about
          # it, and what HiCoach decides, are about that place.
          place = GroupClassPlace.confirmed.find_by(group_class_id: share.group_class_id, learner_id: share.class_month.learner_id) ||
                  share.group_class_place
          if share.coach_cents.positive?
            CoachEarning.create!(coach_profile: share.group_class.coach_profile, group_class_place: place,
                                 source: "class_month", amount_cents: share.coach_cents, earned_at: @now)
          end
          share.update!(status: "earned", group_class_place: place)
        end
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { month_share_not_paid_to_coach: "month #{share.class_month_id}" })
      end
    end

    # A report that the coach didn't show up decides whose the share is.
    def no_show_waits
      GroupClassPlace.confirmed.where(id: NoShowReport.waiting.for_classes.select(:group_class_place_id))
                     .where("group_class_places.group_class_id = class_month_shares.group_class_id " \
                            "AND group_class_places.learner_id = class_months.learner_id")
    end

    def send_back
      waiting = ClassMonthShare.waiting_back.includes(class_month: %i[group_class_series learner payer]).group_by do |share|
        [ share.class_month.group_class_series, share.class_month.learner, share.class_month.payer ]
      end
      waiting.each do |(series, learner, payer), shares|
        CoachLock.with(series.coach_profile) { refund(series, learner, payer, shares.map(&:id)) }
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { month_shares_not_sent_back: "month #{shares.first.class_month_id}" })
      end
      CardRefundsJob.perform_later if CardRefund.where(status: "starting").where.not(class_month_id: nil).exists?
    end

    # Back to the card from the student's payments for this class, the latest first: a month that
    # earlier shares came off was charged less than its classes cost.
    def refund(series, learner, payer, ids)
      shares = ClassMonthShare.waiting_back.where(id: ids)
      cents = shares.sum(:cents)
      ClassMonthShare.where(id: shares.ids).update_all(refunded_at: @now, updated_at: @now)
      self.class.to_card(ClassMonth.where(group_class_series: series, learner: learner, payer: payer), cents)
    end

    def locked(month, &) = CoachLock.with(month.coach_profile, &)

    def leave(month, error)
      @left << month
      Rails.error.report(error, handled: true, context: { class_month_not_finished: "month #{month.id}" })
    end

    def trying(what)
      yield
    rescue Payments::Unavailable => e
      Rails.logger.warn("Subscriptions: #{what}: #{e.message}")
      KeepsFailures.not_done(what, e)
      nil
    end
  end
end
