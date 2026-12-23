module Payments
  # A saved card whose permission has ended (Webhook#card_stopped): HiCoach can't charge it any more. The one whose card
  # it was is told at once, by push and email (Emails::UrgentCard), what they lose without a new card and by when. Nobody
  # is told when nothing booked needs the card, or while their account is switched off.
  module CardStopped
    KIND = "card_stopped".freeze

    # card: already disabled.
    def self.tell(card, now:)
      return if Identity::Access.refused_now?(card.user)

      bookings = at_risk(card.user, now)
      return if bookings.empty?

      Notify.record(user: card.user, kind: KIND, data: { card: card.label, bookings: bookings })
    end

    # What is lost at its deadline with no card, the soonest first. Not what is past its deadline with no hold: the
    # coach chooses there, or it goes ahead, and both have a notice of their own (AskCoach, CardGrace). Nor a week the
    # coach booked as confirmed: with no card it comes as a link to accept (Series::WeekAsLink). Nor one from the old
    # app that goes ahead with no card, whose deadline can still be ahead (CardGrace.paid_at_once).
    def self.at_risk(payer, now)
      lessons = lessons_to_hold(payer, now).reject { Series::WeekAsLink.for?(_1) || CardGrace.paid_at_once?(_1) }
                                           .map { { lesson_id: _1.id, starts_at: _1.starts_at, by: PlaceHold.deadline(_1) } }
      places = places_to_hold(payer, now).map { { place_id: _1.id, starts_at: _1.group_class.starts_at, by: ClassHold.deadline(_1.group_class) } }
      (lessons + places).select { _1[:by] > now }.sort_by { _1[:starts_at] }
                        .map { |booking| booking.merge(booking.slice(:starts_at, :by).transform_values { _1.in_time_zone.iso8601 }) }
    end

    # Lessons they pay for by card, still to come and with no hold yet.
    def self.lessons_to_hold(payer, now)
      Lesson.where(payer: payer, status: "confirmed").where("starts_at > ?", now)
            .where.not(id: CardPayment.for_lessons.where(status: "held").select(:lesson_id))
            .select { Lessons::Payment.new(_1, now: now).card_cents.positive? }
    end

    # The same for places in group classes.
    def self.places_to_hold(payer, now)
      GroupClassPlace.confirmed.where(payer: payer, monthly: false).joins(:group_class).includes(:group_class)
                     .where(group_classes: { status: "open" }).where("group_classes.starts_at > ?", now)
                     .where.not(id: CardPayment.for_classes.where(status: "held").select(:group_class_place_id))
    end
    private_class_method :at_risk
  end
end
