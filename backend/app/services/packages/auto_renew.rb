module Packages
  # Turning a package's auto-renew off or on, from the student's home page on hicoach.app and from the app
  # (spec, "Lesson packages", "Auto-renew": they can turn it off at any time, and turn on a package bought
  # before auto-renew was built). Only the student who bought it can (find).
  module AutoRenew
    # The paid purchase, if this login bought it; else nil.
    def self.find(user, id) = PackagePurchase.packages.paid.find_by(id: id.to_s, payer_id: user.id)

    def self.off(purchase) = purchase.update!(auto_renew: false)

    # Needs a package that can still renew (Renew.switchable?) and a saved card. A package already used up
    # renews now (RenewPackageJob), so shown_cents, what the button said is paid now, has to be what it would take:
    # else nothing is turned on and the refusal says the price (a page read before the credit was used up, or before
    # the price changed). One already on stays as it is, so a second tap asks for no second renewal.
    # Not while the coach's account is shut: nothing renews then, and SwitchedOff.sweep would turn it off again
    # within a minute. Returns what the next package takes from the card now, in cents, for notice; or nil.
    # Raises Requests::Refused.
    def self.on(purchase, user, now:, shown_cents:)
      price = Renew.new(purchase, now: now).price_now_cents
      return price if purchase.auto_renew
      Identity::Access.check_coach!(purchase.coach_profile)
      raise Requests::Refused.new("package_renew_closed", Copy.refusal("package_renew_closed")) unless Renew.switchable?(purchase, now: now)
      raise Requests::Refused.new("card_needed", Copy.refusal("renew_card_needed")) unless user.usable_card(Credits.today(now))
      if price && shown_cents.to_s != price.to_s
        raise Requests::Refused.new("renew_price_not_shown", "Nothing is bought yet. Turning this on now buys the next package for #{Copy.money(price)}.")
      end

      purchase.update!(auto_renew: true)
      RenewPackageJob.perform_later(purchase.id)
      price
    end

    # "Your 10 hours of tennis renews automatically." or "... won't renew automatically."
    # buying_cents: what on returned. The next package is bought just after the answer, so it says so:
    # "The next package is being bought now for S$955."
    def self.notice(purchase, buying_cents: nil)
      [ "Your #{Copy.package_title(purchase.hours, purchase.sport.name)} #{purchase.auto_renew ? 'renews' : "won't renew"} automatically.",
        ("The next package is being bought now for #{Copy.money(buying_cents)}." if buying_cents) ].compact.join(" ")
    end
  end
end
