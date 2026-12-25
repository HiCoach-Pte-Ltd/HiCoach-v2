# Every 5 minutes while payments are on: the cards of students in group classes (spec, "Paying per
# class, the hold", Joshua, 11 Dec 2026). What CardChargesJob and CardHoldsJob do for lessons.
#
# - A class that has ended is charged for (GroupClasses::Settle), and so is one that the student who
#   started it cancelled late, as soon as it is cancelled. A place HiCoach decides is charged after all once the class
#   is settled is charged by itself.
# - A place still owed for whose late payment got as far as the hold has the money taken.
# - A place in a class starting within 6 days, with no hold yet, gets its hold (Payments::ClassHold).
#   A declined card, or no hold by the deadline, gives up the place (GroupClasses::PlaceLost); when
#   Airwallex can't be reached, only no hold by the last try (ClassHold.last_try). A
#   student whose bank wants to approve it is told once for each card (class_needs_approval). A payer who was never
#   set up to pay by card is left alone: they joined before payments were on.
# - A student who approved their payment while joining, and left before the page finished, joins now.
#   One who didn't finish within 15 minutes is let go.
# - Months paid before monthly payments were taken out run to their end (GroupClasses::Subscriptions):
#   a place a paid month covers is never held or charged for, and every other place is. The payer is
#   told before the first of those holds (class_month_ending), so that goes before the holds here.
# - Holds left on places given up in time, and on classes that aren't happening, are let go. Where Airwallex had taken the
#   money in place of holding it, it goes back to the card (Payments::PlaceMoneyBack). So does what a charge took for a lesson
#   that was then cancelled free. When that refund fails and the place or lesson is to be paid after all, it pays (StillHere).
#
# Before any of it, Airwallex is asked about each payment that waits for the student's bank (Payments::AskApprovals).
#
# What Airwallex can't be reached for is left for the next run. So is a class, a place or a hold that fails for another
# reason, which is reported; the rest go on.
class ClassPaymentsJob < ApplicationJob
  include PausesCards
  include KeepsFailures

  queue_as :default
  limits_concurrency(**ONE_RUN, key: "class payments")

  def perform
    return unless Payments.on?

    now = Time.current
    Payments::StillHere.call(now: now)
    @asked = Payments::AskApprovals.new(CardPayment.for_classes, now: now)
    charge(now)
    finish_late_payments(now)
    subscriptions = GroupClasses::Subscriptions.new(now: now)
    subscriptions.tell_before_first_hold
    hold(now, subscriptions)
    finish_joining(now)
    subscriptions.call
    Payments::PlaceMoneyBack.call(now: now)
    let_go(now)
  end

  private

  def charge(now)
    ended = GroupClass.where(status: "open", ends_at: ..now)
    by_starter = GroupClass.where(status: "cancelled", cancelled_reason: "starter")
    ended.or(by_starter).where(settled_at: nil).find_each do |group_class|
      next if group_class.places.any? { @asked.wait?(_1, since: group_class.cancelled_at || group_class.ends_at) }

      trying("class #{group_class.id} not charged for yet") { GroupClasses::Settle.new(group_class, now: now).call }
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { class_not_charged: "GroupClass #{group_class.id}" })
    end
    GroupClassPlace.to_charge_after_all.find_each do |place|
      trying("place #{place.id} not charged after all yet") { GroupClasses::Settle.new(place.group_class, now: now).finish(place) }
    end
  end

  def finish_late_payments(now)
    held = CardPayment.where(status: "held").for_classes.select(:group_class_place_id)
    UnpaidCharge.owing.where(group_class_place_id: held).find_each do |charge|
      trying("unpaid place #{charge.group_class_place_id} not charged yet") { Payments::Unpaid.settle(charge, now: now) }
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { late_payment_not_taken: "GroupClassPlace #{charge.group_class_place_id}" })
    end
  end

  def hold(now, subscriptions)
    held = CardPayment.where(status: "held").for_classes.select(:group_class_place_id)
    due = GroupClassPlace.confirmed.where(monthly: false).joins(:group_class).where.not(id: held)
                         .where(group_classes: { status: "open", starts_at: now..(now + Lessons::Payment::HOLD_DAYS_BEFORE.days) })
    # The card of the student who started a class goes first: if it fails there is no class (PlaceLost), and nobody
    # else's card is held for it, nor are they asked to approve anything.
    starters = "group_classes.started_by_id = group_class_places.learner_id"
    hold_each(due.where(starters), now, subscriptions)
    hold_each(due.where("(#{starters}) IS NOT TRUE"), now, subscriptions)
  end

  def hold_each(due, now, subscriptions)
    due.includes(:learner, :payer, group_class: { coach_profile: :user }).find_each do |place|
      next unless place.payer.airwallex_customer_id && Payments::ClassHold.due?(place.group_class, now)
      # Cancelled since the places were read.
      next unless GroupClass.exists?(id: place.group_class_id, status: "open")
      # Its payer couldn't be told that it is held from now on, after a month paid in one payment.
      next if subscriptions.untold?(place)
      # Got past the switching off: SwitchedOff.sweep gives it up free, not lost as a card that couldn't be held.
      next if Identity::Access.refused_now?(place.payer)
      waiting = place.card_payments.find_by(status: "needs_action")
      next if waiting && @asked.wait?(place, since: Payments::ClassHold.approve_by(place.group_class, waiting))

      payment = trying("place #{place.id} not held yet") { Payments::ClassHold.new(place, now: now).call }
      next if payment&.held?

      if payment&.status == "failed" || now >= decided_at(place.group_class, payment)
        GroupClasses::PlaceLost.new(place, now: now, out_of_reach: @out_of_reach || @asked.out_of_reach?(place),
                                          unsure: @asked.unsure?(place)).call
      elsif payment&.status == "needs_action" && !LeftOverPayment.taken_for(place)
        ask_to_approve(place, payment)
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { place_not_held: "GroupClassPlace #{place.id}" })
    end
  end

  # When a place with nothing held is given up.
  def decided_at(group_class, payment)
    if @out_of_reach then Payments::ClassHold.last_try(group_class)
    elsif payment&.status == "needs_action" then Payments::ClassHold.approve_by(group_class, payment)
    else Payments::ClassHold.deadline(group_class)
    end
  end

  # Told once for each payment that needs them, also by two runs at once (as CardHoldsJob#ask_to_approve), and again when
  # they get longer, because staff had stopped the cards as their time ended (PlaceHold.approve_by).
  def ask_to_approve(place, payment)
    place.with_lock("FOR NO KEY UPDATE") do
      by = Payments::ClassHold.approve_by(place.group_class, payment).in_time_zone.iso8601
      next if Notification.where(user: place.payer, kind: "class_needs_approval")
                          .exists?([ "data->>'payment_id' = ? AND data->>'approve_by' = ?", payment.first_asked_id, by ])

      Notify.record(user: place.payer, kind: "class_needs_approval",
                    data: GroupClasses.place_data(place).merge(
                      payment_id: payment.first_asked_id, amount_cents: payment.amount_cents, coach_name: place.group_class.coach_profile.user.name,
                      approve_by: by
                    ))
    end
  end

  def finish_joining(now)
    GroupClassPlace.paying.includes(:group_class, :payer).group_by { [ _1.group_class, _1.payer ] }.each do |(group_class, payer), places|
      next if GroupClasses::Join.finish(group_class, payer, now: now)

      finish_by = GroupClasses::Join.finish_by(places)
      next if places.any? { |place| @asked.wait?(place, since: finish_by) }

      GroupClasses::Join.let_go(group_class, payer, now: now) if finish_by < now
    rescue Requests::Refused => e
      Rails.logger.info("ClassPaymentsJob: #{payer.id} didn't join class #{group_class.id}: #{e.code}")
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { joining_not_finished: "GroupClass #{group_class.id}, User #{payer.id}" })
    end
  end

  # Also while staff have stopped the cards (PausesCards).
  def let_go(now)
    # Not money Airwallex has taken: it can't be let go, and staff have it on their list (LeftOverPayment).
    # Money taken early for a place that is another payer's by now never pays for it, or that payer's own card isn't held.
    given_up = CardPayment.open.where.missing(:left_over_payment).joins(group_class_place: :group_class)
                          .where("(group_class_places.status = 'cancelled' AND group_class_places.late_charge_cents IS NULL) " \
                                 "OR group_class_places.monthly OR (card_payments.taken_early_at IS NOT NULL AND card_payments.payer_id <> group_class_places.payer_id) " \
                                 "OR (group_classes.status <> 'open' AND " \
                                 "(group_classes.cancelled_reason IS DISTINCT FROM 'starter' OR group_class_places.late_charge_cents IS NULL))")
    given_up.find_each do |payment|
      trying("hold #{payment.id} not released") { Payments::ReleaseHold.new(payment, now: now).call }
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { hold_not_released: "Payment #{payment.id}" })
    end
  end

  # nil, with a line in the log, when Airwallex can't be reached. @out_of_reach: whether this try failed for that, not
  # because Airwallex refused it.
  def trying(what)
    @out_of_reach = false
    yield
  rescue Payments::Unavailable => e
    Rails.logger.warn("ClassPaymentsJob: #{what}: #{e.message}")
    @out_of_reach = e.is_a?(Payments::OutOfReach)
    nil
  ensure
    take_up(what)
    not_done(what, e) if e
  end
end
