module Packages
  # Turning a package's auto-renew off or on, from the student's home page on hicoach.app and from the app
  # (spec, "Lesson packages", "Auto-renew": they can turn it off at any time, and turn on a package bought
  # before auto-renew was built). Only the student who bought it can (find).
  module AutoRenew
    # The paid purchase, if this login bought it; else nil.
    def self.find(user, id) = PackagePurchase.paid.find_by(id: id.to_s, payer_id: user.id)

    def self.off(purchase) = purchase.update!(auto_renew: false)

    # Needs a package that can still renew (Renew.switchable?) and a saved card. A package already used up
    # renews now (RenewPackageJob). One already on stays as it is, so a second tap asks for no second renewal.
    # Not while the coach's account is shut: nothing renews then, and it would charge the card by itself if the
    # account were switched on again. Raises Requests::Refused.
    def self.on(purchase, user, now:)
      return if purchase.auto_renew
      Identity::Access.check_coach!(purchase.coach_profile)
      raise Requests::Refused.new("package_renew_closed", Copy.refusal("package_renew_closed")) unless Renew.switchable?(purchase, now: now)
      raise Requests::Refused.new("card_needed", Copy.refusal("renew_card_needed")) unless user.usable_card(Credits.today(now))

      purchase.update!(auto_renew: true)
      RenewPackageJob.perform_later(purchase.id)
    end

    # "Your 10 hours of tennis renews automatically." or "... won't renew automatically."
    def self.notice(purchase)
      "Your #{Copy.package_title(purchase.hours, purchase.sport.name)} #{purchase.auto_renew ? 'renews' : "won't renew"} automatically."
    end
  end
end
