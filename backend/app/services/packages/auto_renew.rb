module Packages
  # Turning a package's auto-renew off or on, from the student's home page on hicoach.app and from the app
  # (spec, "Lesson packages", "Auto-renew": they can turn it off at any time, and turn on a package bought
  # before auto-renew was built). Only the student who bought it can (find).
  module AutoRenew
    # The paid purchase, if this login bought it; else nil.
    def self.find(user, id) = PackagePurchase.packages.paid.find_by(id: id.to_s, payer_id: user.id)

    # On a page read before the package renewed, what renews by now is the package that followed it: that one is
    # turned off too. Nothing goes back: what it renewed for stays taken. Under the coach's lock, as the renewal is
    # (Renew), so it comes before this or after it. Recommended: Claude's choice, 24 Dec 2026.
    def self.off(purchase)
      CoachLock.with(purchase.coach_profile) do
        all = with_renewals(purchase).each { _1.update!(auto_renew: false) }
        # One being given up too: Airwallex can still turn out to have taken its money (Buy.settle).
        PackagePurchase.where(renewed_from: all, status: "starting").find_each { _1.update!(auto_renew: false) }
      end
    end

    # The purchase and the renewals that followed it, one after another; the last may still be asking the card. A
    # package the student bought by hand is never among them.
    def self.with_renewals(purchase)
      renewal = PackagePurchase.where(renewed_from: purchase, status: %w[paid starting], failure_code: nil).order(:status).first
      [ purchase, *(with_renewals(renewal) if renewal) ]
    end

    # Needs a package that can still renew (Renew.switchable?) and a saved card. A package already used up
    # renews now (RenewPackageJob), so shown_cents, what the button said is paid now, has to be what it would take:
    # else nothing is turned on and the refusal says the price (a page read before the credit was used up, or before
    # the price changed). So has shown, what the packages bought right after it take (RenewsAgain); nil from an app build
    # that doesn't send it. One already on stays as it is, so a second tap asks for no second renewal.
    # Not while staff have renewals off (RenewalSwitch), nor while the coach's account is shut: nothing renews then, and
    # SwitchedOff.sweep would turn it off again within a minute. Whoever was told that it doesn't renew
    # (Renew#stays_off) hears again before it does: renew_notice_at starts afresh.
    # Returns what the next package takes from the card now, in cents, for notice; or nil. Raises Requests::Refused.
    def self.on(purchase, user, now:, shown_cents:, shown: nil)
      raise Requests::Refused.new("package_renew_closed", Copy.refusal("package_renew_off")) unless RenewalSwitch.on?

      price = Renew.new(purchase, now: now).price_now_cents
      return price if with_renewals(purchase).last.auto_renew
      Identity::Access.check_coach!(purchase.coach_profile)
      raise Requests::Refused.new("package_renew_closed", Copy.refusal("package_renew_closed")) unless Renew.switchable?(purchase, now: now)
      raise Requests::Refused.new("card_needed", Copy.refusal("renew_card_needed")) unless user.usable_card(Credits.today(now))
      if price && (shown_cents.to_s != price.to_s || (shown && shown != RenewsAgain.call(purchase.package, purchase.payer, now: now).shown))
        raise Requests::Refused.new("renew_price_not_shown", buying_line(purchase, "Nothing is bought yet. Turning this on now buys the next package for #{Copy.money(price)}.", now: now))
      end

      purchase.update!(auto_renew: true, renew_notice_at: nil)
      RenewPackageJob.perform_later(purchase.id)
      price
    end

    # "Your 10 hours of tennis renews automatically." or "... won't renew automatically."
    # buying_cents: what on returned. The next package is bought just after the answer, so it says so:
    # "The next package is being bought now for S$955."
    # Turned off after it renewed: "Your 10 hours of tennis won't renew again. It had already renewed on Wed 30 Dec:
    # S$750 was charged to your card."
    def self.notice(purchase, buying_cents: nil)
      latest = with_renewals(purchase).last
      return renewed_notice(latest) if off_after_renewing?(purchase)

      [ "Your #{latest.title} #{latest.auto_renew ? 'renews' : "won't renew"} automatically.",
        ("The next package is being bought now for #{Copy.money(buying_cents)}." if buying_cents) ].compact.join(" ")
    end

    # line: what turning it on buys now. With it, said before they do, the packages bought right after that one when their
    # booked lessons use all of it.
    def self.buying_line(purchase, line, now:)
      again = RenewsAgain.call(purchase.package, purchase.payer, now: now).words
      [ line, ("Then #{again}" if again) ].compact.join(" ")
    end

    # Whether the notice tells of money taken: turned off on a page read before it renewed.
    def self.off_after_renewing?(purchase) = with_renewals(purchase).last.then { _1 != purchase && !_1.auto_renew }

    def self.renewed_notice(renewal)
      return "Your #{renewal.title} is renewing now: #{Copy.money(renewal.due_cents)} is taken if your card is accepted. It won't renew again after that." unless renewal.paid?

      charged = ": #{Copy.money(renewal.charged_cents)} was charged to your card" if renewal.charged_cents.positive?
      "Your #{renewal.title} won't renew again. It had already renewed on #{Copy.past_day(renewal.paid_at, Time.current)}#{charged}."
    end
    private_class_method :renewed_notice
  end
end
