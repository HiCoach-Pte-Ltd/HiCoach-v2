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
  #
  # A payment is taken once, for the price the button showed (spec, "A package payment is taken once"). For one
  # link and one login, Airwallex is asked to take money at most once, and every payment taken ends as a paid
  # purchase with its credit:
  # - One open try for a login and a link. A new press first asks Airwallex what became of the one before it and
  #   finishes it if its money was taken, or is held for the amount this press's button showed; otherwise that
  #   payment is cancelled at Airwallex, and only then is the try recorded as given up (give_up). When Airwallex
  #   can't say or won't cancel, the new press is refused and nothing is charged.
  # - Money is only ever taken for a try that is "starting", under the coach's lock, with the try read again.
  # - The page and the app send back the price their button was written with (shown_cents). A try whose price
  #   is no longer that is refused before anything is recorded or asked of the card. So is one whose credit would last
  #   longer or shorter than they said (shown). Only a press is compared, never a payment that finishes later: a
  #   purchase keeps the weeks it was made with.
  # - All of this counts for a login and a package, not for a link: the coach can have sent the package twice. An earlier
  #   payment they were never told went through is the answer to the next press (untold), and nothing is charged.
  #
  # A package is paid once too when it also renews by itself (spec, "A package that renews is paid once"):
  # - Bought by hand once all of its credit is booked or asked for, it takes the renewal's place (stands_in_for_renewal).
  # - A renewal gives up her payments by hand still open before it asks the card (Renew), and a payment that goes through
  #   after the other one gave its credit is let go, or goes back (paid_the_other_way?).
  class Buy
    NOT_SINGAPORE = "card_not_singapore".freeze
    LINK_CLOSED = "package_link_closed".freeze
    # Why a payment ended when the package was paid the other way: it renewed by itself, or was bought by hand.
    RENEWED = "package_renewed".freeze
    BOUGHT_BY_HAND = "bought_by_hand".freeze
    # Why a payment ended when the student pressed again through another link for the same package.
    OTHER_LINK = "other_link".freeze
    # How long an unfinished payment is still asked about (Airwallex's message usually settles it
    # within seconds); after that it is given up. One whose price Airwallex holds and won't take has Renew::LIMIT.
    GIVE_UP_AFTER = 2.days
    # How long a payment that went through without the student being told answers their next press for the package.
    UNTOLD_FOR = 1.day
    # How long after a payment, by hand or by its renewal, they "just" bought the package (just_paid).
    JUST = 10.minutes
    # The refusal that asks first, "Buy another?" (ask_first).
    HAVE_SOME = "package_have_some".freeze
    # What tells the student that such a hold was let go (tell_let_go).
    LET_GO_KIND = "package_not_bought".freeze

    # auto_renew: the student left "Renew automatically" checked (Renew); never kept while staff have it off, as no page
    # shows the box then. promo_code: what they typed.
    # shown_cents: what the button they pressed said the card pays, in cents (PackageLinks::Page#shown_cents);
    # nil from an app build that doesn't send it, and then nothing is compared.
    # shown: how long the page they pressed on said the credit lasts, and what renewing takes besides the price (Buy.shown);
    # nil from an app build that doesn't send it.
    # shown_card: the card it named, the same (Shown.check_card!). Not for the bank's form or PayNow, where they pay with what they pick there.
    # have_minutes: how much of the package they were told they still have when they pressed "Buy another"
    # (ask_first); nil from any other press. latest_purchase: which was their newest purchase of the package as
    # the page they pressed on was drawn, or as they were asked (Buy.latest_purchase).
    def initialize(link, user, now:, auto_renew: true, promo_code: nil, shown_cents: nil, shown: nil, shown_card: nil, have_minutes: nil, latest_purchase: nil)
      @link = link
      @user = user
      @now = now
      @auto_renew = auto_renew && RenewalSwitch.on?
      @promo = promo_code.to_s.strip.presence
      @shown = shown_cents.to_s.strip.presence
      @shown_weeks, @shown_again = shown.presence&.split("+", 2)
      @shown_card = shown_card
      @have = have_minutes.to_s[/\A\d+\z/]&.to_i
      @latest = latest_purchase.to_s.presence
    end

    # What the page says of the package beside its price, to compare and never to show, "52+15000". The weeks, not "Use
    # it by": that day moves on by itself each night, and a page left open overnight then only gives a day more. Then what
    # it takes from the card besides, once it renews (RenewsAgain::Said#shown).
    def self.shown(package, again) = "#{package.expiry_weeks}+#{again.shown}"

    # The id of their newest purchase of the package, by hand or by its renewal; "none" when they never had it, so that a
    # page which says so differs from a press that says nothing.
    def self.latest_purchase(package, payer) = newest_first(package, payer).first&.id || "none"
    def self.newest_first(package, payer)
      PackagePurchase.paid.where(package: package, payer: payer).order(paid_at: :desc, created_at: :desc, id: :desc)
    end

    # Their newest purchase whose money hasn't gone back, when lessons use all of its credit; else nil.
    def self.all_booked(package, payer)
      newest_first(package, payer).find { money_kept?(_1) }.then { _1 if _1&.credit_batch&.left_minutes == 0 }
    end

    # What they paid for the package in the last minutes, by hand or by its renewal, and whose money hasn't gone back.
    # Their phone may never have shown it (M219), and the page they press on can be older than the renewal (M256), so
    # they are asked. Not one that came to renew and whose renewal isn't paid, nor another one's renewal on the link sent
    # for such a renewal: HiCoach may then have sent them this link itself, to approve or to buy again.
    def self.just_paid(link, payer, now:)
      recent = newest_first(link.package, payer).where(paid_at: (now - JUST)..)
      recent = recent.where(renewed_at: nil).or(recent.where(id: PackagePurchase.paid.where(payer: payer).where.not(renewed_from_id: nil).select(:renewed_from_id)))
      recent = recent.where(renewed_from_id: nil) if sent_for_a_renewal?(link, payer)
      recent.find { money_kept?(_1) }
    end

    # Whether HiCoach sent them this link for a renewal that didn't go ahead, to approve it or buy it again, and that
    # package still hasn't renewed. They can have the package twice, and the other one renewed.
    def self.sent_for_a_renewal?(link, payer)
      told = Notification.where(user: payer, kind: Renew::NOT_RENEWED).find_by("data ->> 'link_url' = ?", link.url)
      told.present? && PackagePurchase.paid.where(renewed_from_id: told.data["purchase_id"]).none?
    end

    def self.money_kept?(paid) = paid.card_refunds.none? && paid.card_disputes.none?(&:money_taken?)

    # Returns the PackagePurchase, paid: the one this login already bought through the link when the
    # click is sent again. Raises Requests::Refused (package_link_closed, link_other_account,
    # package_owed, package_renewing(_late), package_renewed, package_stopped, package_have_some, package_card_needed, package_card_declined, package_card_changed, package_needs_approval,
    # card_hold_unavailable, package_price_changed, shown_changed, package_still_checked, or promo_code with why the code can't be used).
    def call
      one_at_a_time do
        give_up_earlier unless bought
        before = bought || untold
        next told(before) if before
        next told(open_purchase) unless Payments.on?

        check!
        card = @user.usable_card(Credits.today(@now))
        refuse("package_card_needed") unless card && @user.airwallex_customer_id
        Shown.check_card!(@shown_card, card)
        purchase = open_purchase
        # The code took the whole price: the credit is given, and nothing goes through Airwallex.
        next told(purchase) if purchase.paid?

        intent_id = opening(purchase) do
          gateway.create_payment(customer_id: @user.airwallex_customer_id, amount_cents: purchase.due_cents, order_id: "package-#{purchase.id}")
        end
        opened(purchase, intent_id)
        hold = gateway.confirm_hold(purchase.intent_id, customer_id: @user.airwallex_customer_id, consent_id: card.consent_id)
        told(finish_hold(purchase, hold, card))
      end
    rescue Payments::Unavailable => e
      Rails.logger.warn("Package link #{@link.id}: #{e.message}")
      refuse("card_hold_unavailable")
    end

    # What Airwallex's form needs, in the browser or in the app; { done: true } when there is nothing for the bank to approve:
    # a promo code took the whole price and the credit is given, or this login has bought through the link
    # already (an earlier try of theirs turned out paid). Raises Requests::Refused (as call, less the card) or
    # Payments::Unavailable.
    def start
      refuse("card_unavailable") unless Payments.on?
      one_at_a_time do
        give_up_earlier unless bought
        next { done: true } if told(bought || untold)

        check!
        purchase = open_purchase
        next { done: true } if purchase.paid? && told(purchase)

        setup = opening(purchase) do
          gateway.start_payment(customer_id: customer_id, amount_cents: purchase.due_cents, order_id: "package-#{purchase.id}")
        end
        opened(purchase, setup.intent_id)
        { intent_id: setup.intent_id, client_secret: setup.client_secret, currency: Payments::CURRENCY,
          env: gateway.env, customer_id: @user.airwallex_customer_id, amount_cents: purchase.due_cents }
      end
    end

    # The form says the payment went through: Airwallex is asked, the money taken and the credit
    # given. Returns the PackagePurchase, paid. Raises Requests::Refused (payment_not_approved, package_renewing(_late),
    # package_renewed, package_stopped, either with _sent_back, package_bought_other_link, card_not_singapore, package_link_closed) or Payments::Unavailable.
    def finish(intent_id)
      # Not by the link: another press may have moved it to the link it was made through (here).
      purchase = by_hand.find_by(intent_id: intent_id.to_s) if intent_id.present?
      refuse("payment_not_approved") unless purchase

      self.class.settle(purchase, now: @now)
      if purchase.paid?
        told(purchase)
        refuse("package_bought_other_link") unless here(purchase) || bought
        return purchase
      end

      refuse_switched_off(purchase)
      refuse_renewed(purchase)
      refuse_bought(purchase)
      refuse(purchase.card_refunds.any? ? "paynow_sent_back" : "paynow_not_in") if purchase.paynow?
      refuse([ NOT_SINGAPORE, LINK_CLOSED ].include?(purchase.failure_code) ? purchase.failure_code : "payment_not_approved")
    end

    # Brings a purchase in line with what Airwallex says about its payment. Returns the purchase.
    # pressed_cents: what the button of a newer press said, when there is one; a hold for any other amount is
    # left for that press to let go (give_up), and is let go here when that press couldn't. Raises
    # Payments::Unavailable when Airwallex can't be asked.
    def self.settle(purchase, now:, pressed_cents: nil)
      return purchase unless purchase.intent_id.present? && %w[starting failed].include?(purchase.status)

      intent = ask(purchase)
      CoachLock.with(purchase.coach_profile) do
        purchase.lock!
        case [ purchase.status, intent.status ]
        when %w[starting REQUIRES_CAPTURE]
          if pressed_cents ? pressed_cents == purchase.due_cents.to_s : !given_up?(purchase)
            take(purchase, intent, now)
          elsif pressed_cents.nil?
            Payments.gateway.release(purchase.intent_id)
            purchase.update!(status: "failed")
          end
        when %w[starting SUCCEEDED] then taken(purchase, now)
        when %w[starting CANCELLED] then purchase.update!(status: "failed", failure_code: purchase.failure_code || "cancelled")
        # A payment that went further after its try had failed or was given up. HiCoach never takes from such
        # a try (give_up cancels its payment first, and take lets its hold go), so this is a payment Airwallex
        # couldn't be told to cancel, or one taken by hand in Airwallex's own pages. The try stays failed and
        # gives no credit: a hold is let go, and money that was taken goes back.
        when %w[failed REQUIRES_CAPTURE] then Payments.gateway.release(purchase.intent_id)
        when %w[failed SUCCEEDED] then send_back(purchase)
        end
        purchase
      end
    end

    # A try that is still "starting" only because Airwallex hasn't cancelled its payment yet: another took its place, the
    # package was renewing, or it is a renewal the student may have been told didn't go ahead, and may have bought again
    # by hand.
    def self.given_up?(purchase)
      [ "replaced", OTHER_LINK, RENEWED ].include?(purchase.failure_code) || (purchase.renewed_from_id.present? && purchase.failure_code.present?)
    end

    # Gives up a try that is still "starting", for good: Airwallex is asked what became of its payment first
    # (settle), so one that was held or taken is finished, not given up. Then, under the coach's lock and with
    # the try read again, its payment is cancelled at Airwallex, and only once Airwallex has cancelled it is the
    # try recorded as failed. So no try is ever given up while its money could still be taken, and a try that
    # was paid in the meantime is left as it is. Returns the purchase as it now stands. Raises
    # Payments::Unavailable when Airwallex can't be asked or won't cancel: the try stays as it was, and whoever
    # asked charges nothing in its place. A payment Airwallex says it doesn't have has nothing to cancel.
    # pressed_cents: as settle.
    #
    # The payment is cancelled inside the coach's lock, so nothing can take it in between; whatever else is
    # done for that coach waits while Airwallex answers.
    def self.give_up(purchase, code, now:, pressed_cents: nil)
      raise Payments::Unavailable, "payments are off" if purchase.intent_id.present? && !Payments.on?

      unknown = false
      begin
        settle(purchase, now: now, pressed_cents: pressed_cents)
      rescue NoSuchPayment => e
        Rails.logger.error("Package purchase #{purchase.id}: Airwallex says it has no payment #{purchase.intent_id} (#{e.message}). " \
                           "The try is given up.")
        unknown = true
      end
      # Why, written before Airwallex is told: when its answer to the cancel is lost, settle later finds the
      # payment cancelled and still knows (a try the bank's form replaces keeps its code's use).
      PackagePurchase.where(id: purchase.id, status: "starting").update_all(failure_code: code)
      CoachLock.with(purchase.coach_profile) do
        purchase.lock!
        next purchase unless purchase.status == "starting"

        # Asked of the try as it is now: its payment can have been opened since it was first read (opened).
        Payments.gateway.release(purchase.intent_id) if purchase.intent_id.present? && !unknown
        purchase.update!(status: "failed", failure_code: code)
        purchase
      end
    end

    # Airwallex's own word that it has no such payment, in answer to being asked about it. A 404 without that
    # word, or in answer to anything else, says nothing about whether money was taken.
    class NoSuchPayment < Payments::Unavailable; end

    def self.ask(purchase)
      Payments.gateway.intent(purchase.intent_id)
    rescue Payments::Unavailable => e
      raise unless e.status == 404 && e.code.to_s.end_with?("not_found")

      raise NoSuchPayment.new(e.message, code: e.code, status: e.status)
    end

    # The price is held on the card and Airwallex wouldn't take it, or its answer was lost.
    class NotTaken < Payments::Unavailable; end

    # Every hour: payments left unfinished are asked about again, and given up after 2 days. A renewal isn't
    # waited for: Renew.cut_short gives it up within the hour. A price that is held and that Airwallex still won't take
    # a day after the payment was opened is let go, as for a renewal (Renew::LIMIT): the student and staff are told.
    # One whose money was taken all the same gives its credit (give_up asks again first).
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
        # Renew.cut_short lets go of a renewal, and reports it.
        late = purchase.renewed_from_id.nil? && purchase.created_at < now - Renew::LIMIT
        begin
          purchase.created_at < now - GIVE_UP_AFTER ? give_up(purchase, "abandoned", now: now) : settle(purchase, now: now)
        rescue NotTaken
          raise unless late

          # "none": the hold is for no price anybody pressed, so it is let go (settle).
          give_up(purchase, Renew::NOT_FINISHED, now: now, pressed_cents: "none")
        end
      rescue Payments::Unavailable => e
        Rails.logger.warn("Package purchase #{purchase.id}: #{e.message}")
        KeepsFailures.not_done("PackagePurchase #{purchase.id}", e)
        # By then it stops this login buying through the link, so it is reported, not only noted.
        Rails.error.report(e, handled: true, context: { package_purchase: purchase.id }) if late
      rescue StandardError => e
        # Whatever is wrong with one purchase, the rest are still settled.
        Rails.error.report(e, handled: true, context: { package_purchase: purchase.id })
      end
      tell_let_go(now: now)
    end

    # Tells the student, once, that the hold for a payment they made by hand was let go (sweep), and staff with an
    # "Error report:" line, which is emailed. Also for one Airwallex cancelled without its answer arriving, which its own
    # message or a later hour ends. With a link to buy it again, unless the package is renewing by itself meanwhile.
    def self.tell_let_go(now:)
      PackagePurchase.where(renewed_from_id: nil, status: "failed", failure_code: Renew::NOT_FINISHED, updated_at: (now - 1.day)..).find_each do |purchase|
        payer = purchase.payer
        next if Identity::Access.refused_now?(payer)

        # Under the lock, so two jobs at once tell them once.
        CoachLock.with(purchase.coach_profile) do
          next if Notification.where(user: payer, kind: LET_GO_KIND).exists?([ "data ->> 'purchase_id' = ?", purchase.id ])

          link = purchase.package_link
          again = PackageLinks::Page.open?(link) && PackageLinks::Page.for_user?(link, payer) && !Renew.under_way?(purchase.package, payer, now: now)
          Notify.record(user: payer, kind: LET_GO_KIND,
                        data: { purchase_id: purchase.id, coach_name: purchase.coach_profile.user.name, hours: purchase.hours,
                                sport_name: purchase.sport.name, link_url: (link.url if again) })
          Rails.error.report(Payments::Unavailable.new("a package payment Airwallex held couldn't be taken in a day and was let go: nothing was taken, and the student is told"),
                             handled: true, context: { package_purchase: purchase.id })
        end
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { package_purchase: purchase.id })
      end
    end

    # The payer closed their account (Student::CloseAccount): their payments still unfinished are given up
    # now, not after GIVE_UP_AFTER. Airwallex is asked first, so money it has already taken still gives its
    # credit; a hold is let go, since no card of a closed account is charged (take). The use of a promo code
    # an ended try was keeping for the bank's form comes back too. Raises Payments::Unavailable when
    # Airwallex can't be asked or won't cancel: sweep then settles what is left, in its own time.
    def self.drop_unfinished(payer, now:)
      PackagePurchase.where(payer: payer, status: "starting").find_each { give_up(_1, "abandoned", now: now) }
      PromoCodes::Uses.give_back_waiting(before: now, now: now, user: payer)
    end

    # The money was taken on an earlier try whose answer never arrived: the purchase is paid and its credit
    # given. Unless someone else bought through the link while the answer was missing (a link nobody was named
    # for can be bought by any login): a link is bought once, so this try fails and its money goes back.
    # PayNow money goes back too when the coach was switched off or removed while its code was open: a card's
    # hold is let go then (take), and here Airwallex has the money before HiCoach hears of it. And it goes back when the
    # same package was paid the other way since (paid_the_other_way?).
    def self.taken(purchase, now)
      coach_gone = purchase.paynow? && Identity::Access.refused_now?(purchase.coach_profile.user)
      refusal = LINK_CLOSED if coach_gone || purchase.package_link&.reload&.bought?
      refusal ||= paid_the_other_way?(purchase)
      return grant(purchase, charged_cents: purchase.due_cents, now: now) unless refusal

      purchase.update!(status: "failed", failure_code: refusal)
      send_back(purchase)
    end

    # RENEWED or BOUGHT_BY_HAND when the student's same package was paid the other way after this payment began: by its
    # renewal, for one made by hand; by hand, for a renewal. Else nil. Read off when the credit was written, under the
    # coach's lock: paid_at is when the job or the press that paid it began.
    def self.paid_the_other_way?(purchase)
      others = PackagePurchase.paid.where(package_id: purchase.package_id, payer_id: purchase.payer_id)
      others = purchase.renewed_from_id ? others.where(renewed_from_id: nil).where.not(id: purchase.renewed_from_id) : others.where.not(renewed_from_id: nil)
      return unless others.joins(:credit_batch).exists?([ "credit_batches.created_at > ?", purchase.created_at ])

      purchase.renewed_from_id ? BOUGHT_BY_HAND : RENEWED
    end

    # Money Airwallex took for a try that is not a purchase goes back to the card in full, once (a CardRefund,
    # sent by CardRefundsJob), as for a month of a weekly class (GroupClasses::PayMonth).
    # Staff see one that fails on the Disagreements page, with "Send it again".
    def self.send_back(purchase)
      return if purchase.card_refunds.any?

      Rails.logger.error("Package purchase #{purchase.id}: Airwallex took its payment #{purchase.intent_id}, and the try had failed " \
                         "(#{purchase.failure_code}). #{purchase.due_cents} cents are going back to the #{purchase.paynow? ? "bank account" : "card"}.")
      purchase.card_refunds.create!(amount_cents: purchase.due_cents)
      CardRefundsJob.perform_later
      tell_sent_back(purchase)
    end

    # They can have closed the page long ago: a PayNow code is still paid after its try was given up. A notice that can't
    # be written is reported, and never undoes the refund: nothing looks at a failed try again.
    def self.tell_sent_back(purchase)
      return if Identity::Access.refused_now?(purchase.payer)

      PackagePurchase.transaction(requires_new: true) do
        Notify.record(user: purchase.payer, kind: "package_money_back",
                      data: { purchase_id: purchase.id, coach_name: purchase.coach_profile.user.name, hours: purchase.hours,
                              sport_name: purchase.sport.name, amount_cents: purchase.due_cents, paynow: purchase.paynow? || nil }.compact)
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { money_back_not_told: "PackagePurchase #{purchase.id}" })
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
      refusal ||= paid_the_other_way?(purchase)
      # Staff turned renewals off since its price was held. Renew.cut_short then tells the student.
      refusal ||= Renew::NOT_FINISHED if purchase.renewed_from_id && !RenewalSwitch.uncached { RenewalSwitch.on? }
      refusal ||= NOT_SINGAPORE unless card_taken?(purchase, intent)
      # Switched off since they approved it: no card of a switched-off account is charged. The payer
      # is as the database has them now: settle has just read the purchase again.
      refusal ||= Identity::Access::CODE if Identity::Access.refused?(purchase.payer)
      if refusal
        purchase.update!(status: "failed", failure_code: refusal)
        Payments.gateway.release(purchase.intent_id)
      else
        begin
          Payments.gateway.capture(purchase.intent_id, purchase.due_cents)
        rescue Payments::Unavailable => e
          raise NotTaken.new(e.message, code: e.code, status: e.status)
        end
        grant(purchase, charged_cents: purchase.due_cents, now: now)
      end
    end

    # A card issued in Singapore or, when Airwallex doesn't say where, the buyer's saved card, which
    # was checked when it was saved.
    def self.card_taken?(purchase, intent)
      return Payments.card_allowed?(intent.issuer_country) if intent.issuer_country

      intent.consent_id.present? && purchase.payer.payment_cards.active.exists?(consent_id: intent.consent_id)
    end

    # The purchase is paid: the credit, the coach's money when it is paid upfront, and the coach and the student told.
    def self.grant(purchase, charged_cents:, now:)
      payer = purchase.payer
      purchase.update!(status: "paid", paid_at: now, charged_cents: charged_cents, failure_code: nil, told_at: nil)
      purchase.package_link&.update!(claimed_by: payer, claimed_at: now)
      CreditBatch.create!(payer: payer, coach_profile: purchase.coach_profile, sport: purchase.sport, source: "package",
                          package_purchase: purchase, minutes: purchase.minutes, added_at: now,
                          expires_on: Credits.today(now) + purchase.expiry_weeks.weeks)
      unless purchase.renewed_from_id
        stands_in_for_renewal(purchase, now)
        told_paid = Renew.tell_paid(purchase)
      end
      # The card is charged by now: something else wrong with the login (an old WhatsApp number) never undoes it.
      unless payer.has_role?("student") || payer.has_role?("parent")
        payer.roles |= [ "student" ]
        payer.save!(validate: false)
      end
      CoachStudent.bought(purchase.coach_profile, payer: payer, on: Credits.today(now))
      Earn.bought(purchase, now: now)
      Notify.record(user: purchase.coach_profile.user, kind: "package_bought",
                    data: { payer_name: payer.name, hours: purchase.hours, sport_name: purchase.sport.name,
                            price_cents: purchase.due_cents, payout: purchase.payout,
                            promo_code: purchase.promo_code&.code, promo_off_cents: purchase.promo_off_cents.nonzero? }.compact)
      # What is still owed for lessons that ended comes first, then the lessons already booked. The
      # card is charged by now, so a failure in handing the credit on never undoes the purchase.
      paid = PayOwed.call(purchase, now: now) if purchase.renewed_from
      Credits::TopUp.attempt(purchase)
      # Not twice: tell_paid can have said that this payment went through.
      unless told_paid
        Notify.record(user: payer, kind: purchase.renewed_from ? "package_renewed" : "package_bought_by_you",
                      data: { purchase_id: purchase.id, coach_name: purchase.coach_profile.user.name, hours: purchase.hours,
                              sport_name: purchase.sport.name, price_cents: purchase.charged_cents, paid_lessons: paid, paynow: purchase.paynow? || nil,
                              # Everything they have with the coach in the sport, not only what this package gave.
                              minutes_left: Credits.balance(payer_id: payer.id, coach_profile_id: purchase.coach_profile_id,
                                                            sport_id: purchase.sport_id, now: now).minutes }.compact)
      end
      purchase
    end

    # She bought by hand the very package that was about to renew: all of its credit is booked, or asked for in a request
    # the coach hasn't answered. That is what the renewal was for, so the earlier one doesn't renew any more, also when
    # the coach declines and its credit comes back. This one renews in turn, as she chose when she bought it. One with
    # credit left still renews once that is booked (Joshua, 11 Dec 2026: "Last credit is booked"). Not one the payer's
    # bank has the payment of: it isn't renewing.
    def self.stands_in_for_renewal(purchase, now)
      PackagePurchase.paid.where(package_id: purchase.package_id, payer_id: purchase.payer_id, auto_renew: true, renewed_at: nil)
                     .where.not(id: purchase.id).includes(:card_disputes, credit_batch: :credit_uses).each do |earlier|
        next if earlier.credit_batch.nil? || earlier.credit_batch.left_minutes.positive? || earlier.card_disputes.any?(&:money_taken?)

        earlier.update!(renewed_at: now)
      end
    end

    private_class_method :sent_for_a_renewal?, :given_up?, :ask, :take, :card_taken?, :taken, :send_back, :stands_in_for_renewal, :tell_let_go

    private

    def gateway = Payments.gateway

    # One try at a time for a link, and for a login and a package through any link, across requests (a double click, the
    # app and the page at once): a try gives up the one before it (open_purchase), so two in flight would each hold the
    # card and only one hold be taken. The second waits, reads the link again and finds it bought. The locks
    # belong to the database connection, not to a transaction, as Airwallex can take seconds and
    # what is saved along the way must stay saved when the try is refused.
    # Always the link's lock first: a try takes one of each, so two never wait for each other.
    def one_at_a_time(&)
      locked("package_link:#{@link.id}") { locked("package:#{@link.package_id}:#{@user.id}", &) }
    end

    def locked(name)
      key = [ name ]
      connection = ActiveRecord::Base.connection
      begin
        connection.exec_query("SELECT 1 FROM pg_advisory_lock(#{CoachLock::KEY_SQL})", "PackageLinkLock", key)
      rescue ActiveRecord::QueryCanceled
        # A web server's database stops a wait after 30 seconds (config/database.yml), and the bank can take longer to
        # answer the press before this one: nobody knows yet what becomes of that payment.
        refuse("package_still_checked")
      end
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
      refuse_renewing
      return unless Payments.on?

      ask_first
    end

    # Asked before they pay for another of the same package: one they just bought (just_paid), one they still have credit
    # of (Joshua, M257), or one whose credit lessons use all of, bought or renewed since the page was opened (M258). "Buy
    # another" sends back how much they were told they have and which purchase was their newest: with more than that by
    # now, because a lesson was cancelled meanwhile, or a newer purchase, they are asked again. So one yes never buys twice.
    def ask_first
      left = Credits.package_balance(@link.package, @user, now: @now)
      newest = self.class.latest_purchase(@link.package, @user)
      return if @have && left.minutes <= @have && @latest == newest

      question =
        if (just = self.class.just_paid(@link, @user, now: @now))
          Copy.package_just_bought(just, left: left.minutes)
        elsif left.minutes.positive?
          Copy.package_have_some(left, now: @now)
        # Not on a page opened since, nor by a build that doesn't say.
        elsif @latest && @latest != newest && (paid = self.class.all_booked(@link.package, @user)) && paid.id != @latest
          Copy.package_all_booked(paid, now: @now)
        end
      raise ::Requests::Refused.new(HAVE_SOME, question) if question
    end

    # The purchase this login has already paid for through the link, as the link stands when asked.
    def bought = @link.purchase.then { _1 if _1 && _1.payer_id == @user&.id }

    # This login's payments by hand for the package, through any link.
    def by_hand = PackagePurchase.where(package_id: @link.package_id, payer: @user, renewed_from_id: nil)

    def earlier_tries = by_hand.where(status: "starting").order(:created_at)

    # The same package, paid for through another link and never said to be: Airwallex's answer was lost, so the student was
    # told to try again, and it went through after all, a moment ago or by Airwallex's own message. Or this press began
    # before the other was answered (their phone stopped waiting, or both were pressed at once). Not one whose money has
    # gone back since. Nil for a link they can't buy through, which is then refused.
    def untold
      return unless theirs_to_buy?

      standing(by_hand.paid.where("told_at IS NULL OR told_at > ?", @now).where(paid_at: (@now - UNTOLD_FOR)..))&.then { here(_1) }
    end

    # The newest of these whose money hasn't gone back since.
    def standing(paid) = paid.order(paid_at: :desc).find { self.class.money_kept?(_1) }

    # A package they paid for through another link becomes what was bought through this one, so the page they are on says
    # so, and the other link can be bought through again. Nil when this link can't be bought through.
    def here(purchase)
      CoachLock.with(@link.coach_profile) do
        purchase.reload
        next purchase if purchase.package_link_id == @link.id
        next unless @link.reload && theirs_to_buy?

        purchase.package_link&.update!(claimed_by: nil, claimed_at: nil)
        purchase.update!(package_link: @link)
        @link.update!(claimed_by: @user, claimed_at: purchase.paid_at)
        @link.reload
        purchase
      end
    end

    def theirs_to_buy? = PackageLinks::Page.live?(@link) && PackageLinks::Page.for_user?(@link, @user)

    # The answer to this press is that the package is bought. Returns the purchase.
    def told(purchase)
      purchase.update!(told_at: Time.current) if purchase && purchase.told_at.nil?
      purchase
    end

    # An earlier try by this login for this package is given up before anything else (Buy.give_up: Airwallex is
    # asked what became of its payment, and cancels it), so one login never has two payments open for one package.
    # One that turned out paid is the answer: the link is bought, and nothing more is asked of the card. It
    # renews as this press says, the last thing the student chose; that is written first, because a small
    # package can be used up, and renew, the moment it is paid. A hold is only taken when it is for what this
    # press showed: the same amount, for credit that lasts as long, there and in the package as it is now, and with
    # nothing more to renew for at once.
    # A press that sends no amount (an older app) lets it go and pays today's price. When Airwallex can't say,
    # Payments::Unavailable is raised and nothing is charged. A PayNow code Airwallex won't cancel can still be paid until it runs out, so they are told that.
    # A link they can't buy through ends no payment begun through another. Once one turned out paid, any other still open
    # (from before a press settled those through every link) is let go, never taken as well.
    def give_up_earlier
      tries = theirs_to_buy? ? earlier_tries : earlier_tries.where(package_link: @link)
      paid = false
      tries.each do |purchase|
        # Off when renewing would now take something else than their page said: this one may turn out paid already.
        purchase.update!(auto_renew: @auto_renew && !renews_otherwise?)
        weeks = @link.package.expiry_weeks.to_s
        pressed = @shown if !paid && !renews_otherwise? && [ weeks, @shown_weeks || weeks ].all?(purchase.expiry_weeks.to_s)
        # Through another link, the use of its promo code comes back at once, for this link (PromoCodes::Uses::WAITS).
        Buy.give_up(purchase, purchase.package_link_id == @link.id ? "replaced" : OTHER_LINK, now: @now, pressed_cents: pressed || "none")
        paid ||= purchase.reload.paid?
      rescue Payments::Unavailable => e
        # The hourly check lets it go: one with this mark is never taken (given_up?).
        next PackagePurchase.where(id: purchase.id, status: "starting").update_all(failure_code: OTHER_LINK) if paid

        refuse_renewing
        raise unless purchase.paynow?

        Rails.logger.warn("Package purchase #{purchase.id}, by PayNow: #{e.message}")
        refuse("paynow_still_open")
      end
      @link.reload
    end

    # With "Renew automatically" on: lessons booked or cancelled since the page was drawn change what the card pays besides
    # the price, in the same minute (RenewsAgain).
    def renews_otherwise?
      @auto_renew && @shown_again && @shown_again != RenewsAgain.call(@link.package, @user, now: @now).shown
    end

    # A fresh purchase of the package as it is now, less what the promo code typed takes off.
    #
    # The purchase is made under the coach's lock, where the link and the code are read again and the code's
    # use is counted, so two people can never both take a code's last use. What the card pays is compared there
    # with what the button said (shown_cents), and how long the credit lasts and what renewing takes with what the page said
    # (shown): when the price, the code, the weeks or that have changed since the page was drawn, the try is refused and nothing is charged. A use the earlier try held moves to this one when the same
    # code is sent, and is given back when it isn't (PromoCodes::Uses.count_on_purchase!).
    # With nothing to pay (payments are off, or the code took the whole price) the credit is given there.
    def open_purchase
      CoachLock.with(@link.coach_profile) do
        @link.reload
        next bought if bought

        check!
        # One open try for a login and a package: none is left here, as each press waits its turn (one_at_a_time)
        # and gives up the one before it (give_up_earlier).
        raise Payments::Unavailable, "an earlier try is still open" if earlier_tries.exists?

        quote = Quote.call(@link.package, payer: @user, typed: @promo, now: @now, link: @link)
        price_changed = @shown && @shown != quote.due_cents.to_s
        weeks_changed = @shown_weeks && @shown_weeks != @link.package.expiry_weeks.to_s
        others = [ ("how long the credit lasts" if weeks_changed), ("what renewing takes from your card" if renews_otherwise?) ].compact
        raise ::Requests::Refused.new(Shown::CODE, Copy.shown_changed([ ("the price" if price_changed), *others ], "bought")) if others.any?
        refuse("package_price_changed") if price_changed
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

    # Airwallex has opened the payment. The try is read again under the coach's lock: the package can have begun to renew
    # meanwhile, which gave the try up with no payment to cancel (Renew#paid_by_hand?). The payment is then cancelled
    # before anyone is shown it or asked to pay it. It is written on the try all the same, so money that comes for it
    # goes back (settle).
    def opened(purchase, intent_id)
      open = CoachLock.with(purchase.coach_profile) do
        purchase.lock!
        purchase.update!(intent_id: intent_id)
        purchase.status == "starting"
      end
      return if open

      gateway.release(intent_id)
      refuse_switched_off(purchase)
      refuse_renewed(purchase)
      refuse("card_hold_unavailable")
    end

    # card: the one asked.
    def finish_hold(purchase, hold, card)
      if hold.status == "held"
        self.class.settle(purchase, now: @now)
        return purchase if purchase.paid?

        refuse_switched_off(purchase)
        refuse_renewed(purchase)
        refuse(purchase.failure_code == LINK_CLOSED ? LINK_CLOSED : declined(card))
      end
      self.class.give_up(purchase, hold.status == "needs_action" ? "needs_approval" : hold.failure_code.presence || "declined", now: @now)
      return purchase if purchase.paid?

      refuse_renewed(purchase)
      refuse(hold.status == "needs_action" ? "package_needs_approval" : declined(card))
    end

    # A card they replaced in another window while it was asked is refused because of that: nothing is wrong with the new
    # one. It isn't asked here, as the button named the old one.
    def declined(card)
      now = @user.payment_cards.active.first
      now && now.id != card.id ? "package_card_changed" : "package_card_declined"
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

    # The package renewed by itself, or was about to, while she was paying for it by hand: nothing was taken, or it is
    # going back. She has the credit only when the renewal was paid: its card can have been declined since.
    def refuse_renewed(purchase)
      return unless purchase.failure_code == RENEWED

      renewed = self.class.paid_the_other_way?(purchase)
      refuse(renewed ? "package_renewed_sent_back" : "package_stopped_sent_back") if purchase.card_refunds.any?
      refuse("package_renewed") if renewed
      package = purchase.package
      refuse(Renew.under_way?(package, @user, now: @now) ? Renew.under_way_code(package, @user, now: @now) : "package_stopped")
    end

    def refuse_renewing
      refuse(Renew.under_way_code(@link.package, @user, now: @now)) if Renew.under_way?(@link.package, @user, now: @now)
    end

    # The bank's form was still open on this link when they paid through another: they aren't told to try again.
    def refuse_bought(purchase)
      return unless purchase.failure_code == OTHER_LINK && purchase.card_refunds.none?

      refuse("package_bought_other_link") if by_hand.paid.exists?(paid_at: purchase.created_at..)
    end

    # The account was switched off while the payment was being made: nothing was taken, and the words
    # say why, not that the card was declined.
    def refuse_switched_off(purchase)
      return unless purchase.failure_code == Identity::Access::CODE

      raise ::Requests::Refused.new(Identity::Access::CODE, Identity::Access.sentence(purchase.payer))
    end
  end
end
