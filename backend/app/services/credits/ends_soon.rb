module Credits
  # One notice before credit ends (Joshua's Q26): 14 days before its last day, the payer reads how much of it isn't
  # booked yet and until when they can book with it (credit_ends_soon, Push::Words::Money).
  #
  # - One for each payer, coach and last day, whatever the number of batches. Each batch keeps the day it was told for,
  #   saved together with the notice, so a run that stops halfway, or two at once, never tells it twice. Credit staff
  #   extend has a new last day, and so a new notice before it.
  # - Credit with less than 14 days left when it is first looked at (moved from the old app, extended by a few days, or
  #   free again after a cancellation) is told about at the next run, with its true last day. Credit from a package
  #   or given back always lasts longer than that when it is new (Package::EXPIRY_WEEKS, GIVEN_BACK_LASTS).
  # - Credit a lesson has reserved isn't counted: it is still used for that lesson, also after its last day.
  # - It says to book only when the payer can (why_not). An account that is shut is told nothing.
  # - Credit moved from the old app is emailed too, once, because its holder may not have opened the new app yet
  #   (Emails::MovedCredit; question Q88, waits for Joshua). No other credit is.
  # - PackageCreditsJob runs it every hour, and it tells only from 10 am to 8 pm: a run that was missed is made up.
  module EndsSoon
    KIND = "credit_ends_soon".freeze
    DAYS = 14
    HOURS = (10...20)

    def self.sweep(now:)
      return unless HOURS.cover?(now.in_time_zone(ZONE).hour)

      not_told(CreditBatch.where(expires_on: today(now)..(today(now) + DAYS))).distinct
        .pluck(:payer_id, :coach_profile_id, :expires_on).each do |payer_id, coach_profile_id, expires_on|
        tell(CreditBatch.where(payer_id: payer_id, coach_profile_id: coach_profile_id, expires_on: expires_on), now)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { credit_ends_soon: [ payer_id, coach_profile_id, expires_on ] })
      end
    end

    def self.today(now) = Credits.today(now)
    def self.not_told(batches) = batches.where("ends_soon_told_for IS DISTINCT FROM expires_on")

    # credit: a payer's credit with one coach that ends on one day. Locked first, as a booking locks it.
    def self.tell(credit, now)
      CreditBatch.transaction do
        batches = credit.order(:id).lock.includes(:sport, :credit_uses, :payer, coach_profile: :user).to_a
        told, untold = batches.partition { _1.ends_soon_told_for == _1.expires_on }
        open = batches.select { _1.left_minutes.positive? }
        # All booked, for now: said if some of it comes free again.
        next if untold.empty? || open.empty? || Identity::Access.refused_now?(open.first.payer)

        CreditBatch.where(id: untold).update_all(ends_soon_told_for: untold.first.expires_on)
        record(open, now) if told.empty?
      end
    end

    def self.record(open, now)
      payer, coach = open.first.payer, open.first.coach_profile
      sports = open.map(&:sport).uniq
      Notify.record(user: payer, kind: KIND,
                    data: { coach_name: coach.user.name, coach_slug: coach.slug, sport_name: (sports.sole.name if sports.one?),
                            minutes_left: open.sum(&:left_minutes), expires_on: open.first.expires_on.iso8601, today: today(now).iso8601,
                            why_not: why_not(payer, coach, now), moved: open.select(&:moved?).map(&:id).presence }.compact)
    end

    # Why the payer can't book with the coach now, or nil when they can.
    def self.why_not(payer, coach, now)
      return "coach_off" unless Identity::Access.bookable?(coach)
      return "stopped" if BookingStop.stopped?(payer)
      return "blocked" if Conversation.find_by(coach_profile: coach, person: payer)&.blocked?
      return "owed" if Payments.on? && UnpaidCharge.owing_by?(payer)

      "no_times" unless Requests::Book.open?(coach) && Coach::NextFreeTime.call(coach, length_minutes: Requests::Book::LENGTHS.min, now: now)
    end

    private_class_method :today, :not_told, :tell, :record, :why_not
  end
end
