module Packages
  # Package auto-renew (spec, "Lesson packages", Joshua, 11 Dec 2026). A package bought with the box
  # checked renews by itself:
  #
  # - With 1 hour of its credit left, the student is told it will renew and for how much
  #   (package_renews_soon), once; or that they are asked first, or need a card, when it wouldn't.
  # - As soon as the last of its credit is reserved for a lesson, the same package is bought again at
  #   its current price with the student's saved card, as a new purchase with no link (renewed_from
  #   says which one it follows). A lesson request waiting for the coach doesn't count until the coach
  #   accepts it: one they decline gives its credit back and nothing is bought (Joshua, 11 Dec 2026). Buy.grant gives the credit, tells the coach (package_bought) and
  #   tells the student (package_renewed). The new purchase renews in turn.
  # - It is tried once. It doesn't go ahead, and the student is told why (package_renewal_stopped),
  #   when the coach has paused or deleted the package, changed its hours, raised its price or made its
  #   credit last shorter (the student is asked first: a fresh link to buy it as it is now), or the student has no saved
  #   card or is stopped from booking.
  # - A student who owes for a lesson is still renewed, and the new credit pays off their unpaid
  #   lessons with that coach in that sport (PayOwed, from Buy.grant).
  # - A card that is declined buys nothing: auto-renew is turned off and the student is emailed a link
  #   to buy it again with another card (package_renewal_declined). When the student saved another card in that
  #   moment, that one is asked first, once (M243).
  # - When the bank wants the student to approve the payment (3-D Secure), nothing is taken yet: the
  #   student is emailed a link to the package, where they pay and their bank asks them to approve
  #   (package_renewal_needs_approval). "Renew automatically" stays checked there, so the package
  #   they buy renews in turn.
  # - Nothing while the student's bank has the package's payment (a dispute; Packages::Chargeback): its
  #   credit was taken, not used.
  #
  # - Nothing while HiCoach is closed for a short while (Paused): the next hour's run takes it up.
  # - Nothing while staff have automatic renewal off (RenewalSwitch): the student is told what credit is left (stays_off).
  #
  # Credits::Settle asks for this as soon as a lesson's reservation leaves a package with an hour or
  # less, and when the coach accepts a request that took some of it (RenewPackageJob);
  # PackageCreditsJob runs it every hour too, in case that was missed.
  class Renew
    NOTICE_MINUTES = 60
    NOT_FINISHED = "not_finished".freeze
    # How long a renewal is tried while Airwallex holds the price and won't take it, or won't open its payment. The
    # student can't buy the package by hand meanwhile (under_way?), so it ends: the hold is let go, and the student and
    # staff are told.
    LIMIT = 1.day
    # Tries come an hour apart. One this long before the next belongs to an earlier time the package was to renew.
    SAME_RUN = 6.hours
    # Airwallex won't end a payment the student began by hand, so what becomes of that one is waited for.
    PAYING_BY_HAND = "paying_by_hand".freeze
    # A renewal that ended with nothing to tell the student: it is tried again, or they bought the package by hand.
    NOTHING_TO_TELL = [ "unavailable", PAYING_BY_HAND, Buy::BOUGHT_BY_HAND ].freeze
    # Tells the student that one still isn't settled after LIMIT, and then that they had paid for it by hand.
    WAITING_KIND = "package_renewal_waiting".freeze
    # What says a renewal didn't go ahead: one of these for each package, never two.
    NOT_RENEWED = %w[package_renewal_stopped package_renewal_declined package_renewal_needs_approval].freeze

    # What the student hears with an hour left: that it renews (nil), or one of these that stops it.
    SAID_BEFORE = [ nil, "price_changed", "shorter_credit", "no_card" ].freeze
    # Why nothing renews while staff have it off.
    OFF = "renewals_off".freeze

    # Whether auto-renew can be switched on or off for it: not renewed yet, still on offer, its credit
    # still bookable, and its payment not back with the payer's bank (nothing renews then). None while staff have it off.
    def self.switchable?(purchase, now:)
      return false unless RenewalSwitch.on?

      batch = purchase.credit_batch
      purchase.paid? && purchase.renewed_at.nil? && purchase.package.on_sale? && batch.present? &&
        batch.expires_on >= Credits.today(now) && purchase.card_disputes.none?(&:money_taken?)
    end

    # Whether the package is renewing for this login by itself: its card has been asked for the price and what became of
    # it isn't known yet, or the renewal is due and only waits for its job. Nobody buys the package by hand meanwhile
    # (Buy), or they would pay for it twice. One being given up (failure_code) is never taken, so it stops nobody.
    def self.under_way?(package, payer, now:)
      return false unless payer && Payments.on?

      theirs = PackagePurchase.where(package: package, payer: payer)
      theirs.where(status: "starting", failure_code: nil).where.not(renewed_from_id: nil).exists? ||
        theirs.paid.where(auto_renew: true, renewed_at: nil).any? { new(_1, now: now).price_now_cents }
    end

    # Whether that has gone on for longer than LIMIT, as Airwallex can't say what became of a payment for it: the
    # renewal's own, or one the student began by hand that it waits for (paid_by_hand?).
    def self.waiting_long?(package, payer, now:)
      theirs = PackagePurchase.where(package: package, payer: payer)
      theirs.where(status: "starting", created_at: ..(now - LIMIT)).where.not(renewed_from_id: nil).exists? ||
        theirs.paid.where(auto_renew: true, renewed_at: nil).any? do |purchase|
          renew = new(purchase, now: now)
          renew.price_now_cents && renew.tried_for_long?(PAYING_BY_HAND)
        end
    end

    # Why nobody buys it by hand while under_way?: the code of the sentence (Copy.refusal).
    def self.under_way_code(package, payer, now:)
      waiting_long?(package, payer, now: now) ? "package_renewing_late" : "package_renewing"
    end

    # A payment made by hand gave its credit (Buy.grant). Someone told that a payment was still being looked into hears
    # that it went through, once.
    def self.tell_paid(purchase)
      theirs = PackagePurchase.where(package_id: purchase.package_id, payer_id: purchase.payer_id)
      waited = Notification.where(user_id: purchase.payer_id, kind: WAITING_KIND).order(:created_at).last
      return unless waited && waited.data["reason"] == "waiting" && (earlier = theirs.find_by(id: waited.data["purchase_id"]))

      new(earlier, now: purchase.paid_at).tell_paid(purchase)
    end

    # Opens only the packages in their last hour of credit that hasn't expired: call does nothing for any other, and
    # checks each again.
    def self.sweep(now:)
      PackagePurchase.paid.where(auto_renew: true, renewed_at: nil, id: last_hour(now).select(:package_purchase_id)).find_each do |purchase|
        new(purchase, now: now).call
      rescue Payments::Unavailable => e
        Rails.logger.warn("Package renewal #{purchase.id}: #{e.message}")
        KeepsFailures.not_done("PackagePurchase #{purchase.id}", e)
      rescue StandardError => e
        # Whatever is wrong with one package, the rest still renew.
        Rails.error.report(e, handled: true, context: { package_not_renewed: purchase.id })
      end
    end

    # How many packages renew once their credit is used up, if staff have it on (Admin::RenewalSwitchesController).
    def self.chosen_count(now:)
      PackagePurchase.paid.where(auto_renew: true, renewed_at: nil).joins(:credit_batch)
                     .where(credit_batches: { expires_on: Credits.today(now).. }).where.not(id: last_hour(now).select(:package_purchase_id)).count
    end

    # CreditBatch#left_minutes is NOTICE_MINUTES or less, asked of the database.
    def self.last_hour(now)
      CreditBatch.where(expires_on: Credits.today(now)..).where(<<~SQL.squish, NOTICE_MINUTES)
        credit_batches.minutes - credit_batches.paid_back_minutes -
          (SELECT COALESCE(SUM(credit_uses.minutes), 0) FROM credit_uses
           WHERE credit_uses.credit_batch_id = credit_batches.id AND credit_uses.status <> 'returned') <= ?
      SQL
    end

    # Every hour: a renewal that stopped in the middle, because the server died or Airwallex stopped answering. One the
    # card was held for gives its credit after all (Buy.settle). Any other is given up, since a renewal is tried once, and
    # the student hears it didn't renew, with a link to buy it: only once Airwallex has cancelled the payment, so what
    # they then buy is never paid twice. Until it has, nothing is said and it is asked again an hour later. One that
    # Airwallex's own message ended first is among those that failed in the last day.
    # After LIMIT, or once staff turned renewals off, a hold Airwallex wouldn't take is let go in place of tried again.
    # One Airwallex can't be asked about by then is reported to staff every hour, and stays: whether its money was taken
    # isn't known, so nobody pays again. The student is told once that it is being looked into (tell_waiting).
    def self.cut_short(now:)
      renewals = PackagePurchase.where.not(renewed_from_id: nil).where(created_at: ..(now - 10.minutes))
      ended = renewals.where(status: "failed", updated_at: (now - 1.day)..).where.not(failure_code: NOTHING_TO_TELL)
      renewals.where(status: "starting").or(ended).includes(:renewed_from).find_each do |renewal|
        new(renewal.renewed_from, now: now).cut_short(renewal)
      rescue Payments::Unavailable => e
        Rails.logger.warn("Package renewal #{renewal.id}: #{e.message}")
        KeepsFailures.not_done("PackagePurchase #{renewal.id}", e)
        if renewal.created_at < now - LIMIT
          Rails.error.report(e, handled: true, context: { package_purchase: renewal.id })
          new(renewal.renewed_from, now: now).tell_waiting
        end
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { package_purchase: renewal.id })
      end
    end

    def initialize(purchase, now:)
      @purchase = purchase
      @now = now
    end

    # Raises Payments::Unavailable when Airwallex can't be reached before a payment was made; the
    # renewal is then tried again later.
    # Nothing at all while the student's account, or the coach's, is switched off (Identity::Access):
    # no card is charged, and nobody is told of a renewal that can't happen.
    def call
      return stays_off unless RenewalSwitch.on?
      return if Paused.on?

      batch = @purchase.credit_batch
      return unless @purchase.paid? && @purchase.auto_renew && @purchase.renewed_at.nil?
      return unless renewable?(batch)

      left = batch.left_minutes
      if left.zero? && !waiting_for_coach?(batch) then renew
      elsif left <= NOTICE_MINUTES then tell_soon
      end
    end

    def cut_short(renewal)
      if renewal.status == "starting"
        late = renewal.created_at < @now - LIMIT
        # "none": a hold is for no price anybody pressed, so it is let go (Buy.settle).
        Buy.give_up(renewal, renewal.failure_code || NOT_FINISHED, now: @now, pressed_cents: ("none" if late || !RenewalSwitch.on?))
        tell_staff(renewal) if late && !renewal.paid?
      end
      return if renewal.paid? || NOTHING_TO_TELL.include?(renewal.failure_code)
      return if Identity::Access.refused_now?(payer) || !Identity::Access.bookable?(@purchase.coach_profile)

      # Under the lock, so two jobs at once tell the student once.
      CoachLock.with(@purchase.coach_profile) { stop(NOT_FINISHED) unless told_not_renewed? }
    end

    # Whether the tries that ended with this code, one an hour until now, go back further than LIMIT.
    def tried_for_long?(code)
      first = @now
      PackagePurchase.where(renewed_from: @purchase, failure_code: code).order(created_at: :desc).pluck(:created_at).each do |at|
        break if first - at > SAME_RUN

        first = at
      end
      first <= @now - LIMIT
    end

    # Under the lock, so two jobs at once tell the student once.
    def tell_waiting
      return if Identity::Access.refused_now?(payer)

      CoachLock.with(@purchase.coach_profile) do
        tell(WAITING_KIND, reason: "waiting") unless told_not_renewed? || told?(WAITING_KIND)
      end
    end

    def tell_paid(by_hand)
      return if told_not_renewed? || PackagePurchase.paid.exists?(renewed_from: @purchase)

      tell(WAITING_KIND, reason: "paid", price_cents: by_hand.charged_cents)
    end

    # Why it wouldn't renew now, or nil: Home says it before the last hour is booked (Student::Home).
    def why_not
      return "package_#{package.status}" unless package.active?
      # HiCoach's fee changed and now passes the package's price: nobody can buy it until the coach sets one.
      return "package_under_fee" if package.under_its_fee?
      return "price_changed" if package.hours != @purchase.hours || package.price_cents > @purchase.price_cents
      return "shorter_credit" if package.expiry_weeks < @purchase.expiry_weeks
      return "account_stopped" if BookingStop.stopped?(payer)
      return unless Payments.on?

      "no_card" unless payer.usable_card(Credits.today(@now)) && payer.airwallex_customer_id
    end

    # What booking the last of its credit will take from the card, in cents, once it is down to its last hour (as
    # the student is told then, tell_soon); nil before that, or when it wouldn't renew. Nil also once its credit is
    # used up: the next one is being bought now, which reads like a second charge if a later one is promised too.
    def price_soon_cents
      batch = @purchase.credit_batch
      return unless Payments.on? && renewable?(batch) && batch.left_minutes <= NOTICE_MINUTES && why_not.nil?

      package.price_cents if batch.left_minutes.positive? || waiting_for_coach?(batch)
    end

    # The sentence for that, before the last hour is booked, or while the last of it waits for the coach's answer: on
    # Home, and where the same package is bought by hand (PackageLinks::Page).
    def last_hour_line
      cents = price_soon_cents
      return unless cents
      unless @purchase.credit_batch.left_minutes.positive?
        coach = Copy.first_name(@purchase.coach_profile.user.name)
        return "All of its credit is booked or asked for: once #{coach} accepts what you asked for, #{Copy.money(cents)} is taken from your card."
      end

      [ "It is down to its last hour: once that is booked, #{Copy.money(cents)} is taken from your card.", weekly_line ].compact.join(" ")
    end

    # A weekly lesson's next week is made by itself, 4 weeks ahead, and takes that hour without anybody booking:
    # "Your weekly lesson can book it by itself, as soon as Wed 10 Mar." The day that week is made. Nil with no such
    # week, or with none before the credit's last day. Recommended: Claude's choice, 23 Dec 2026.
    def weekly_line
      batch = @purchase.credit_batch
      day = RecurringSeries.where(status: "active", payer: payer, coach_profile: @purchase.coach_profile, sport_id: batch.sport_id)
                           .filter_map { Series::Extend.new(_1, now: @now).next_made_on(before: batch.expires_on) }.min
      "Your weekly lesson can book it by itself, as soon as #{Copy.day(day)}." if day
    end

    # The price of the first of these packages that renews once its credit is used up, in cents, or nil.
    def self.next_cents(batches, now:)
      batches.filter_map(&:package_purchase).lazy.filter_map { new(_1, now: now).price_when_used_up_cents }.first if Payments.on?
    end

    # What using up its credit takes from the card, in cents; nil when it wouldn't renew.
    def price_when_used_up_cents
      return unless @purchase.paid? && @purchase.auto_renew && @purchase.renewed_at.nil?

      package.price_cents if renewable?(@purchase.credit_batch) && why_not.nil?
    end

    # Whether credit from a renewal is on its way to the lesson: its payer has a package for it that renews, and all of
    # its credit is spoken for. It renews in a moment, or once the coach accepts what holds the last of it, and the new
    # credit pays for the lessons it reaches (Credits::TopUp).
    def self.coming_for?(lesson, now:)
      theirs = PackagePurchase.paid.where(payer_id: lesson.payer_id, coach_profile_id: lesson.coach_profile_id, auto_renew: true, renewed_at: nil)
      theirs.includes(:credit_batch).any? do |purchase|
        batch = purchase.credit_batch
        batch&.sport_id == lesson.sport_id && batch.left_minutes.zero? && new(purchase, now: now).price_when_used_up_cents
      end
    end

    # What turning auto-renew on would take from the card at once, in cents: the package's price when its
    # credit is used up (no request waiting for the coach holds the last of it) and it would renew as it is
    # (renewable?, why_not), with payments on; else nil, also once it has been renewed. The student is told before they turn it on (Student::App::PackagesScreen).
    def price_now_cents
      batch = @purchase.credit_batch
      return unless Payments.on? && @purchase.renewed_at.nil? && renewable?(batch)
      return if batch.left_minutes.positive? || waiting_for_coach?(batch) || why_not

      package.price_cents
    end

    private

    # The checks call makes before anything else, so the line price_now_cents backs is never said where call does nothing.
    def renewable?(batch) = RenewalSwitch.on? && usable?(batch)

    def usable?(batch)
      return false if Identity::Access.refused_now?(payer) || !Identity::Access.bookable?(@purchase.coach_profile)
      # Its credit is gone because the payer's bank took its payment back, not because it was used
      # (Chargeback): no card is charged for another.
      return false if @purchase.card_disputes.any?(&:money_taken?)

      batch.present? && batch.expires_on >= Credits.today(@now)
    end

    def package = @purchase.package
    def payer = @purchase.payer
    def gateway = Payments.gateway

    # shortcut: checked outside the coach lock, so a coach declining in the same second as the
    # renewal still renews it (the credit stays usable). Move it into the lock in renew if seen.
    def waiting_for_coach?(batch) = batch.waiting_for_coach?

    def tell_soon
      reason = why_not
      return unless package.on_sale? && SAID_BEFORE.include?(reason)
      # Each lesson that takes some of the last hours starts a job that comes here, so two can come at once: the
      # one that writes the time is the one that tells.
      return if PackagePurchase.where(id: @purchase.id, renew_notice_at: nil).update_all(renew_notice_at: @now, updated_at: @now).zero?

      tell("package_renews_soon", price_cents: package.price_cents, reason: reason, **weeks)
    end

    # Staff have renewals off. In its last hour a package that was to renew stops for good, so its buyer is never told this
    # and charged all the same once it is on again. They are told what credit is left; so is, once, who has an hour left
    # of a package that didn't renew anyway, as nobody was offered the box.
    # shortcut: the hourly run looks only at those that were to renew, so one of the others isn't told if its own job is
    # lost. Widen Renew.sweep if that is seen.
    def stays_off
      batch = @purchase.credit_batch
      return unless batch && @purchase.paid? && @purchase.renewed_at.nil? && batch.left_minutes <= NOTICE_MINUTES

      mine = PackagePurchase.where(id: @purchase.id, renewed_at: nil)
      # With nothing to book (the payer's bank has its money, say) nobody is told, but it stops too: a dispute won once
      # renewals are on again would else charge for it.
      return mine.where(auto_renew: true).update_all(auto_renew: false, updated_at: @now) unless usable?(batch)

      stamps = { renew_notice_at: @now, updated_at: @now }
      stopped = mine.where(auto_renew: true).update_all(auto_renew: false, **stamps).positive?
      return unless stopped || (batch.left_minutes.positive? && mine.where(renew_notice_at: nil).update_all(stamps).positive?)

      tell("package_renews_soon", price_cents: package.price_cents, reason: OFF, stopped: stopped, minutes_left: batch.left_minutes,
                                  coach_slug: (@purchase.coach_profile.slug if PackageLinks::Offered.new(@purchase.coach_profile, payer, now: @now).sells?(package)))
    end

    # The new purchase is made in the same lock, so under_way? never misses it.
    def renew
      reason = renewal = nil
      CoachLock.with(@purchase.coach_profile) do
        @purchase.reload
        next unless @purchase.auto_renew && @purchase.renewed_at.nil? && RenewalSwitch.uncached { RenewalSwitch.on? }

        @purchase.update!(renewed_at: @now)
        reason = why_not
        renewal = PackagePurchase.create!(snapshot) unless reason
      end
      if renewal then charge(renewal)
      elsif reason then stop(reason)
      end
    end

    def told_not_renewed? = told?(NOT_RENEWED)

    def told?(kinds)
      Notification.where(user: payer, kind: kinds).exists?([ "data ->> 'purchase_id' = ?", @purchase.id ])
    end

    def stop(reason)
      link = fresh_link if package.on_sale?
      tell("package_renewal_stopped", reason: reason, price_cents: package.price_cents, link_url: link&.url, **weeks)
    end

    # How long the credit would last bought again, and how long it lasted.
    def weeks = { weeks: package.expiry_weeks, weeks_before: @purchase.expiry_weeks }

    def charge(purchase)
      return Buy.grant(purchase, charged_cents: 0, now: @now) unless Payments.on?
      return if paid_by_hand?(purchase)

      begin
        purchase.update!(intent_id: gateway.create_payment(customer_id: payer.airwallex_customer_id, amount_cents: purchase.due_cents,
                                                           order_id: "package-#{purchase.id}"))
      rescue Payments::Unavailable
        # Nothing was asked of the card: try again later, for as long as LIMIT.
        purchase.update!(status: "failed", failure_code: "unavailable")
        if tried_for_long?("unavailable")
          tell_staff(purchase)
          return stop(NOT_FINISHED)
        end
        @purchase.update!(renewed_at: nil)
        raise
      end
      # When Airwallex can't be reached from here on, or the server dies, the purchase stays "starting" and
      # cut_short finishes it within the hour.
      hold = ask_the_card(purchase)
      if hold.status == "held"
        Buy.settle(purchase, now: @now)
        return if purchase.reload.paid?

        # Staff turned renewals off while the card was asked (Buy.take): the card said yes.
        if purchase.failure_code == NOT_FINISHED
          @purchase.update!(auto_renew: false)
          return stop(NOT_FINISHED)
        end
      end
      return needs_approval(purchase) if hold.status == "needs_action"

      declined(purchase, hold.failure_code.presence || hold.status)
    end

    # The saved card is asked for the price; and, when that one said no and the student has saved another meanwhile, that one,
    # once. It is the same payment at Airwallex, which can be paid only once whichever card pays it.
    def ask_the_card(purchase)
      card = card_now
      hold = begin
        ask(purchase, card)
      rescue Payments::Unavailable => e
        # Saving a card ends the old one's permission, which Airwallex refuses with an error in place of a bank's no.
        raise unless refused?(e) && replaced(card)
      end
      return hold if hold && hold.status != "declined"

      new_card = replaced(card)
      new_card ? ask(purchase, new_card) : hold
    rescue Payments::Unavailable => e
      # An error for the new card after the bank's no to the old one: declined, as if there were no new card. Nothing is held,
      # as Airwallex answered; and it is asked again before the payment is given up (Buy.give_up).
      raise unless hold && refused?(e)

      hold
    end

    # Airwallex answered, and won't: not that it can't be reached, is too busy or refuses HiCoach's key.
    def refused?(error) = error.status.to_i.between?(400, 499) && [ 401, 403, 408, 429 ].exclude?(error.status)

    def ask(purchase, card) = gateway.confirm_hold(purchase.intent_id, customer_id: payer.airwallex_customer_id, consent_id: card.consent_id)
    # Read afresh: the same question is otherwise answered from the query cache.
    def card_now = PaymentCard.uncached { payer.usable_card(Credits.today(@now)) }
    def replaced(card) = card_now.then { _1 unless _1 == card }

    # Before the card is asked: a payment for the package the student began by hand and hasn't finished is given up, so
    # it can't be paid as well (Buy.give_up: Airwallex is asked first, and one that went through is finished). No new one
    # can begin now (under_way?). When one was paid, the student has the credit and this renewal ends. When Airwallex
    # can't say, or won't cancel it, no card is asked and it is tried again an hour later; unless one was paid all the
    # same, by the page or Airwallex's message while Airwallex didn't answer here, or before another couldn't be
    # cancelled. After LIMIT the student is told that it is being looked into.
    def paid_by_hand?(purchase)
      open = PackagePurchase.where(package: package, payer: payer, renewed_from_id: nil, status: "starting").order(:created_at).to_a
      open.each { Buy.give_up(_1, Buy::RENEWED, now: @now) }
      return false unless open.any?(&:paid?) || Buy.paid_the_other_way?(purchase)

      purchase.update!(status: "failed", failure_code: Buy::BOUGHT_BY_HAND)
      true
    rescue Payments::Unavailable
      # Under the lock: one paid from here on finds the renewal open again, and stands in for it (Buy.grant).
      paid = CoachLock.with(@purchase.coach_profile) do
        found = open.any?(&:paid?) || Buy.paid_the_other_way?(purchase)
        purchase.update!(status: "failed", failure_code: found ? Buy::BOUGHT_BY_HAND : PAYING_BY_HAND)
        @purchase.update!(renewed_at: nil) unless found
        found
      end
      return true if paid

      tell_waiting if self.class.waiting_long?(package, payer, now: @now)
      raise
    end

    # An "Error report:" line, which emails staff (docs/deploy/live.md, "Watching it").
    def tell_staff(renewal)
      Rails.error.report(Payments::Unavailable.new("a package renewal wasn't finished in a day and was given up: nothing was taken, and the student is told"),
                         handled: true, context: { package_purchase: renewal.id })
    end

    def needs_approval(purchase)
      return if paid_after_all?(purchase, "needs_approval")

      tell("package_renewal_needs_approval", price_cents: purchase.price_cents, link_url: fresh_link.url)
    end

    def declined(purchase, code)
      # Airwallex's message can have paid it meanwhile.
      return if purchase.status == "starting" && paid_after_all?(purchase, code)

      @purchase.update!(auto_renew: false)
      tell("package_renewal_declined", price_cents: purchase.price_cents, link_url: fresh_link.url)
    end

    # Gives the payment up, unless it was paid meanwhile. When Airwallex can't be asked or won't cancel, the
    # student is told all the same, and cut_short gives it up (a hold it finds by then is let go); except for one that
    # was held, which can still turn out paid.
    def paid_after_all?(purchase, code)
      Buy.give_up(purchase, code, now: @now).paid?
    rescue Payments::Unavailable
      raise if code == "held"

      false
    end

    # A link only this student can buy the package through, as the coach would send.
    def fresh_link
      PackageLink.create!(coach_profile: @purchase.coach_profile, package: package, payer: payer)
    end

    def snapshot
      { package: package, coach_profile: @purchase.coach_profile, sport: package.sport, payer: payer, hours: package.hours,
        price_cents: package.price_cents, expiry_weeks: package.expiry_weeks, payout: package.payout,
        renewed_from: @purchase, auto_renew: true }
    end

    def tell(kind, **data)
      Notify.record(user: payer, kind: kind,
                    data: { purchase_id: @purchase.id, coach_name: @purchase.coach_profile.user.name, hours: @purchase.hours,
                            sport_name: @purchase.sport.name }.merge(data))
    end
  end
end
