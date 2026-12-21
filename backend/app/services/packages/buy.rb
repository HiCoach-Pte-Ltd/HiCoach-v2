module Packages
  # A student buys a package through its link (spec, "Lesson packages", "Package money" and "Payment
  # links": one click once they are signed in and have a card).
  #
  # - call: the click. The price is taken from the student's saved card and the credit given at
  #   once. A card that is declined buys nothing. When the bank wants to approve the payment with
  #   the student, that try is let go and they approve a fresh one in Airwallex's own form on the
  #   page (start, then finish), where HiCoach's server never receives a card number.
  # - The form is told to hold the price, not take it. HiCoach then asks Airwallex what happened,
  #   never trusting the browser, and takes the money only when the link can still be bought through
  #   and the card was issued in Singapore; otherwise the hold is let go and nothing is taken.
  # - Once the money is taken the credit is given: a CreditBatch lasting the package's weeks from
  #   today. "Paid upfront" puts the price less HiCoach's fee in the coach's wallet now; "Paid per
  #   lesson" puts it in as the credit is used (Packages::Earn). The coach is told (package_bought).
  #
  # A purchase keeps the package as it was when the student started paying. Airwallex's message
  # about the payment runs the same check (settle), so a student who closes the page after their
  # bank approved still gets their credit. Someone with a lesson that is still unpaid pays for it
  # first, as before booking.
  #
  # On a site where payments are off (no Airwallex keys) the credit is given without paying, as
  # lessons there are confirmed without paying, and the coach receives nothing for it.
  #
  # A coach's promo code the student typed (spec, "Promo codes", "A coach's code on a package") comes off
  # this purchase: the card is asked for the price less what the code takes off (Quote,
  # PackagePurchase#due_cents), and HiCoach's fee and the coach's money follow what was charged. The login's
  # use of the code is counted when the purchase is made, under the coach's lock, and given back when that
  # payment fails or is given up (PromoCodes::Uses). A try the bank wants to approve with the student keeps
  # the use: the login's next try through the same link takes it over, so the bank's form asks for the price
  # they pressed even when the code has stopped since, and sweep gives it back when nobody comes back within
  # GIVE_UP_AFTER. A code that takes the whole price gives the credit with
  # nothing paid, as a site with payments off does: no payment at Airwallex, no fee, nothing for the coach.
  class Buy
    NOT_SINGAPORE = "card_not_singapore".freeze
    LINK_CLOSED = "package_link_closed".freeze
    # How long an unfinished payment is still asked about (Airwallex's message usually settles it
    # within seconds); after that it is given up.
    GIVE_UP_AFTER = 2.days

    # auto_renew: the student left "Renew automatically" checked (Renew). promo_code: what they typed.
    def initialize(link, user, now:, auto_renew: true, promo_code: nil)
      @link = link
      @user = user
      @now = now
      @auto_renew = auto_renew
      @promo = promo_code.to_s.strip.presence
    end

    # Returns the PackagePurchase, paid: the one this login already bought through the link when the
    # click is sent again. Raises Requests::Refused (package_link_closed, link_other_account,
    # package_owed, package_card_needed, package_card_declined, package_needs_approval,
    # card_hold_unavailable, or promo_code with why the code can't be used).
    def call
      one_at_a_time do
        bought = @link.purchase
        next bought if bought && bought.payer_id == @user&.id
        next open_purchase unless Payments.on?

        check!
        card = @user.usable_card(Credits.today(@now))
        refuse("package_card_needed") unless card && @user.airwallex_customer_id
        purchase = open_purchase
        # The code took the whole price: the credit is given, and nothing goes through Airwallex.
        next purchase if purchase.paid?

        intent_id = opening(purchase) do
          gateway.create_payment(customer_id: @user.airwallex_customer_id, amount_cents: purchase.due_cents, order_id: "package-#{purchase.id}")
        end
        purchase.update!(intent_id: intent_id)
        hold = gateway.confirm_hold(purchase.intent_id, customer_id: @user.airwallex_customer_id, consent_id: card.consent_id)
        finish_hold(purchase, hold)
      end
    rescue Payments::Unavailable => e
      Rails.logger.warn("Package link #{@link.id}: #{e.message}")
      refuse("card_hold_unavailable")
    end

    # What Airwallex's form in the browser needs; { done: true } when a promo code took the whole price, so
    # the credit is given and the bank has nothing to approve. Raises Requests::Refused (as call, less the
    # card) or Payments::Unavailable.
    def start
      refuse("card_unavailable") unless Payments.on?
      one_at_a_time do
        check!
        purchase = open_purchase
        next { done: true } if purchase.paid?

        setup = opening(purchase) do
          gateway.start_payment(customer_id: customer_id, amount_cents: purchase.due_cents, order_id: "package-#{purchase.id}")
        end
        purchase.update!(intent_id: setup.intent_id)
        { intent_id: setup.intent_id, client_secret: setup.client_secret, currency: Payments::CURRENCY,
          env: gateway.env, customer_id: @user.airwallex_customer_id }
      end
    end

    # The form says the payment went through: Airwallex is asked, the money taken and the credit
    # given. Returns the PackagePurchase, paid. Raises Requests::Refused (payment_not_approved,
    # card_not_singapore, package_link_closed) or Payments::Unavailable.
    def finish(intent_id)
      purchase = PackagePurchase.find_by(intent_id: intent_id.to_s, payer: @user, package_link: @link) if intent_id.present?
      refuse("payment_not_approved") unless purchase

      self.class.settle(purchase, now: @now)
      return purchase if purchase.paid?

      refuse_switched_off(purchase)
      refuse([ NOT_SINGAPORE, LINK_CLOSED ].include?(purchase.failure_code) ? purchase.failure_code : "payment_not_approved")
    end

    # Brings a purchase in line with what Airwallex says about its payment. Returns the purchase.
    # Raises Payments::Unavailable when Airwallex can't be asked.
    def self.settle(purchase, now:)
      return purchase unless purchase.status == "starting" && purchase.intent_id.present?

      intent = Payments.gateway.intent(purchase.intent_id)
      CoachLock.with(purchase.coach_profile) do
        purchase.reload
        next purchase unless purchase.status == "starting"

        case intent.status
        when "REQUIRES_CAPTURE" then take(purchase, intent, now)
        # The money was taken on an earlier try whose answer never arrived.
        when "SUCCEEDED" then grant(purchase, charged_cents: purchase.due_cents, now: now)
        when "CANCELLED" then purchase.update!(status: "failed", failure_code: "cancelled")
        end
        purchase
      end
    end

    # Every hour: payments left unfinished are asked about again, and given up after 2 days.
    def self.sweep(now:)
      # A try that stopped before its payment was opened (the server fell over): nothing was asked of the
      # card, and it is given up after the same wait, so the use of its promo code comes back.
      PackagePurchase.where(status: "starting", intent_id: nil, created_at: ..(now - GIVE_UP_AFTER))
                     .find_each { _1.update!(status: "failed", failure_code: "abandoned") }
      # A try the bank wanted to approve keeps its code's use for the bank's form. Nobody opened the form, or
      # the next try was refused before it could take the use over. The wait runs from when the use was first
      # counted, so trying again never makes it longer.
      PromoCodes::Uses.give_back_waiting(before: now - GIVE_UP_AFTER, now: now)
      PackagePurchase.where(status: "starting").where.not(intent_id: nil).where(created_at: ..(now - 10.minutes)).find_each do |purchase|
        settle(purchase, now: now)
        next unless purchase.reload.status == "starting" && purchase.created_at < now - GIVE_UP_AFTER

        purchase.update!(status: "failed", failure_code: "abandoned")
        Payments.gateway.release(purchase.intent_id)
      rescue Payments::Unavailable => e
        Rails.logger.warn("Package purchase #{purchase.id}: #{e.message}")
      end
    end

    # The payer closed their account (Student::CloseAccount): their payments still unfinished are given up
    # now, not after GIVE_UP_AFTER. Airwallex is asked first, so money it has already taken still gives its
    # credit; a hold is let go, since no card of a closed account is charged (take). The use of a promo code
    # an ended try was keeping for the bank's form comes back too. Raises Payments::Unavailable when
    # Airwallex can't be asked: sweep then settles what is left, in its own time.
    def self.drop_unfinished(payer, now:)
      PackagePurchase.where(payer: payer, status: "starting").find_each do |purchase|
        settle(purchase, now: now)
        next unless purchase.reload.status == "starting"

        purchase.update!(status: "failed", failure_code: "abandoned")
        Payments.gateway.release(purchase.intent_id) if purchase.intent_id.present?
      end
      PromoCodes::Uses.give_back_waiting(before: now, now: now, user: payer)
    end

    # The price is held on the card: taken if the purchase can go ahead, let go if not.
    def self.take(purchase, intent, now)
      link = purchase.package_link
      # What the card pays (the price less a promo code) is tested against the purchase's own fee, the one in
      # force when the student started paying, not today's: a fee that starts while their bank is asking them
      # closes nothing under way.
      still_open = link.nil? || (PackageLinks::Page.live?(link) && purchase.covers_its_fee? && PackageLinks::Page.for_user?(link, purchase.payer))
      refusal = LINK_CLOSED unless still_open
      # The coach was switched off or removed since they approved it: credit nobody could book with.
      refusal ||= LINK_CLOSED if Identity::Access.refused_now?(purchase.coach_profile.user)
      refusal ||= NOT_SINGAPORE unless card_taken?(purchase, intent)
      # Switched off since they approved it: no card of a switched-off account is charged. The payer
      # is as the database has them now: settle has just read the purchase again.
      refusal ||= Identity::Access::CODE if Identity::Access.refused?(purchase.payer)
      if refusal
        purchase.update!(status: "failed", failure_code: refusal)
        Payments.gateway.release(purchase.intent_id)
      else
        Payments.gateway.capture(purchase.intent_id, purchase.due_cents)
        grant(purchase, charged_cents: purchase.due_cents, now: now)
      end
    end

    # A card issued in Singapore or, when Airwallex doesn't say where, the buyer's saved card, which
    # was checked when it was saved.
    def self.card_taken?(purchase, intent)
      return Payments.card_allowed?(intent.issuer_country) if intent.issuer_country

      intent.consent_id.present? && purchase.payer.payment_cards.active.exists?(consent_id: intent.consent_id)
    end

    # The purchase is paid: the credit, the coach's money when it is paid upfront, and the coach told;
    # for a renewal, the student too.
    def self.grant(purchase, charged_cents:, now:)
      payer = purchase.payer
      purchase.update!(status: "paid", paid_at: now, charged_cents: charged_cents)
      purchase.package_link&.update!(claimed_by: payer, claimed_at: now)
      CreditBatch.create!(payer: payer, coach_profile: purchase.coach_profile, sport: purchase.sport, source: "package",
                          package_purchase: purchase, minutes: purchase.minutes, added_at: now,
                          expires_on: Credits.today(now) + purchase.expiry_weeks.weeks)
      payer.update!(roles: payer.roles | [ "student" ]) unless payer.has_role?("student") || payer.has_role?("parent")
      Earn.bought(purchase, now: now)
      Notify.record(user: purchase.coach_profile.user, kind: "package_bought",
                    data: { payer_name: payer.name, hours: purchase.hours, sport_name: purchase.sport.name,
                            price_cents: purchase.due_cents, payout: purchase.payout,
                            promo_code: purchase.promo_code&.code, promo_off_cents: purchase.promo_off_cents.nonzero? }.compact)
      # What is still owed for lessons that ended comes first, then the lessons already booked. The
      # card is charged by now, so a failure in handing the credit on never undoes the purchase.
      paid = PayOwed.call(purchase, now: now) if purchase.renewed_from
      Credits::TopUp.attempt(purchase)
      if purchase.renewed_from
        Notify.record(user: payer, kind: "package_renewed",
                      data: { purchase_id: purchase.id, coach_name: purchase.coach_profile.user.name, hours: purchase.hours,
                              sport_name: purchase.sport.name, price_cents: purchase.charged_cents, paid_lessons: paid,
                              minutes_left: purchase.credit_batch.reload.left_minutes })
      end
      purchase
    end

    private_class_method :take, :card_taken?

    private

    def gateway = Payments.gateway

    # One try at a link at a time, across requests (a double click, the app and the page at once): a
    # try gives up the one before it (open_purchase), so two in flight would each hold the card and
    # only one hold be taken. The second waits, reads the link again and finds it bought. The lock
    # belongs to the database connection, not to a transaction, as Airwallex can take seconds and
    # what is saved along the way must stay saved when the try is refused.
    def one_at_a_time
      key = [ "package_link:#{@link.id}" ]
      connection = ActiveRecord::Base.connection
      connection.exec_query("SELECT 1 FROM pg_advisory_lock(#{CoachLock::KEY_SQL})", "PackageLinkLock", key)
      begin
        @link.reload
        yield
      ensure
        connection.exec_query("SELECT pg_advisory_unlock(#{CoachLock::KEY_SQL})", "PackageLinkLock", key)
      end
    end

    def check!
      refuse(LINK_CLOSED) unless PackageLinks::Page.open?(@link)
      refuse("link_other_account") unless PackageLinks::Page.for_user?(@link, @user)
      refuse("coach_off") unless Identity::Access.bookable?(@link.coach_profile)
      refuse("account_stopped") if BookingStop.stopped?(@user)
      refuse("package_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
    end

    # A fresh purchase of the package as it is now, less what the promo code typed takes off; an earlier
    # try by this login through this link is given up, and its hold let go if it got that far. The purchase
    # is made under the coach's lock, where the link and the code are read again and the code's use is
    # counted, so two people can never both take a code's last use. A use the earlier try held moves to this
    # one when the same code is sent, and is given back when it isn't (PromoCodes::Uses.count_on_purchase!).
    # With nothing to pay (payments are off, or the code took the whole price) the credit is given there.
    def open_purchase
      PackagePurchase.where(package_link: @link, payer: @user, status: "starting").find_each { give_up(_1, "replaced") }
      CoachLock.with(@link.coach_profile) do
        @link.reload
        check!
        quote = Quote.call(@link.package, payer: @user, typed: @promo, now: @now, link: @link)
        purchase = PackagePurchase.create!(snapshot(quote))
        PromoCodes::Uses.count_on_purchase!(quote.code, payer: @user, purchase: purchase, waiting: PromoCodes::Uses.waiting(@link, @user, now: @now),
                                            now: @now)
        self.class.grant(purchase, charged_cents: 0, now: @now) unless Payments.on? && purchase.due_cents.positive?
        purchase
      end
    rescue PromoCodes::Refused => e
      raise ::Requests::Refused.new("promo_code", e.message)
    end

    # The purchase is stamped with the fee the quote was worked out with, not one read a moment later, so
    # the price a promo code was allowed to leave is tested against that same fee when the card is taken.
    def snapshot(quote)
      package = @link.package
      { package: package, package_link: @link, coach_profile: @link.coach_profile, sport: package.sport, payer: @user,
        hours: package.hours, price_cents: quote.price_cents, expiry_weeks: package.expiry_weeks, payout: package.payout,
        auto_renew: @auto_renew, promo_code: quote.code, promo_off_cents: quote.off_cents, fee_id: quote.fee.id }
    end

    # Opening the purchase's payment at Airwallex. When Airwallex can't be reached nothing was asked of the
    # card, and sweep never looks at a try with no payment: the try ends here, so the use of its promo code
    # comes back at once.
    def opening(purchase)
      yield
    rescue Payments::Unavailable
      purchase.update!(status: "failed", failure_code: "unavailable")
      raise
    end

    def finish_hold(purchase, hold)
      if hold.status == "held"
        self.class.settle(purchase, now: @now)
        return purchase if purchase.paid?

        refuse_switched_off(purchase)
        refuse(purchase.failure_code == LINK_CLOSED ? LINK_CLOSED : "package_card_declined")
      end
      give_up(purchase, hold.status == "needs_action" ? "needs_approval" : hold.failure_code.presence || "declined")
      refuse(hold.status == "needs_action" ? "package_needs_approval" : "package_card_declined")
    end

    def give_up(purchase, code)
      purchase.update!(status: "failed", failure_code: code)
      gateway.release(purchase.intent_id) if purchase.intent_id.present?
    rescue Payments::Unavailable => e
      # Nothing was taken; Airwallex drops a payment nobody finishes.
      Rails.logger.warn("Package purchase #{purchase.id}: #{e.message}")
    end

    # The login's Airwallex customer, made the first time it pays for anything.
    def customer_id
      @user.with_lock do
        @user.update!(airwallex_customer_id: gateway.create_customer(@user)) if @user.airwallex_customer_id.blank?
        @user.airwallex_customer_id
      end
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end

    # The account was switched off while the payment was being made: nothing was taken, and the words
    # say why, not that the card was declined.
    def refuse_switched_off(purchase)
      return unless purchase.failure_code == Identity::Access::CODE

      raise ::Requests::Refused.new(Identity::Access::CODE, Identity::Access.sentence(purchase.payer))
    end
  end
end
