module Packages
  # What a package costs a login who typed a promo code (spec, "Promo codes", "A coach's code on a package").
  # The one place it is worked out: the package page says it, and Buy asks the card for it and keeps it on
  # the purchase.
  #
  # - Only a coach's own code that works on packages (PromoCodes::Find). It comes off the package's price as
  #   it stands, so also off a package the coach already priced as a discount (rule 18).
  # - A code can take the whole price: then nothing is paid and no fee is taken.
  # - A code that would leave a price above S$0 but under the lowest a package of those hours can cost (its
  #   own fee) is refused, so nothing is sold at a price the fee would exceed. The purchase doesn't exist yet,
  #   so the fee is the one in force now (Fees.now). The quote names it (fee) and Buy stamps the purchase
  #   with that same fee, so what is allowed here is what Buy.take lets through, also when a fee change
  #   starts in between (PackagePurchase#covers_its_fee?).
  # - A login whose bank wants to approve the payment keeps its use of the code through the same link until
  #   the payment is finished or given up (PromoCodes::Uses.waiting). That code is theirs already, so it is
  #   not looked up again: stopped, ended or used up by others since, it still comes off (once counted, the
  #   price stands). Two limits: the package's price must still be the one they pressed, and the use is
  #   kept for 2 days from when it was first counted.
  Quote = Data.define(:code, :price_cents, :off_cents, :fee) do
    # typed: nil or blank takes nothing off. link: the link the login buys through, when there is one. Raises
    # PromoCodes::Refused with what the person reads. It only reads: Buy counts the use.
    def self.call(package, payer:, typed:, now:, link: nil)
      price = package.price_cents
      fee = Fees.now
      return new(code: nil, price_cents: price, off_cents: 0, fee: fee) if typed.blank?

      code = kept(PromoCodes::Uses.waiting(link, payer, now: now), typed, price) if link
      code ||= PromoCodes::Find.call(typed: typed, coach: package.coach_profile, sport: package.sport, payer: payer, package: true, now: now)
      off = PromoCodes::Price.off_cents(code, price)
      least = fee.package_minimum_cents(package.hours)
      if (1...least).cover?(price - off)
        raise PromoCodes::Refused, "#{code.code} would bring this package under #{Copy.money(least)}, the lowest price a " \
                                   "#{package.hours}-hour package can have, so it can't be used here."
      end

      new(code: code, price_cents: price, off_cents: off, fee: fee)
    end

    # The code of the use this login still holds, when it is the one typed. It stands for the price the
    # student pressed and no other: once the package's price has changed, a percentage would come off a sum
    # they never saw, so the code is refused. Going on without it gives the use back.
    def self.kept(use, typed, price)
      code = use&.promo_code
      return unless code && code.code == PromoCodes.word(typed)
      return code if use.package_purchase.price_cents == price

      raise PromoCodes::Refused, "The package's price changed, so #{code.code} can't be used now."
    end
    private_class_method :kept

    # What the student pays.
    def due_cents = price_cents - off_cents
  end
end
