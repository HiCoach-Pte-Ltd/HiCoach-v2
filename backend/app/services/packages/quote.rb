module Packages
  # What a package costs a login who typed a promo code (spec, "Promo codes", "A coach's code on a package").
  # The one place it is worked out: the package page says it, and Buy asks the card for it and keeps it on
  # the purchase.
  #
  # - Only a coach's own code that works on packages (PromoCodes::Find). It comes off the package's price as
  #   it stands, so also off a package the coach already priced as a discount (rule 18).
  # - A code can take the whole price: then nothing is paid and no fee is taken.
  # - A code that would leave a price above S$0 but under the lowest a package of those hours can cost
  #   (Package.min_price_cents: its own fee) is refused, so nothing is sold at a price the fee would exceed.
  # - A login whose bank wants to approve the payment keeps its use of the code through the same link until
  #   the payment is finished or given up (PromoCodes::Uses.waiting). That code is theirs already, so it is
  #   not looked up again: stopped, ended or used up by others since, it still comes off (once counted, the
  #   price stands).
  Quote = Data.define(:code, :price_cents, :off_cents) do
    # typed: nil or blank takes nothing off. link: the link the login buys through, when there is one. Raises
    # PromoCodes::Refused with what the person reads. It only reads: Buy counts the use.
    def self.call(package, payer:, typed:, now:, link: nil)
      price = package.price_cents
      return new(code: nil, price_cents: price, off_cents: 0) if typed.blank?

      kept = PromoCodes::Uses.waiting(link, payer)&.promo_code if link
      code = kept if kept&.code == PromoCodes.word(typed)
      code ||= PromoCodes::Find.call(typed: typed, coach: package.coach_profile, sport: package.sport, payer: payer, package: true, now: now)
      off = PromoCodes::Price.off_cents(code, price)
      least = Package.min_price_cents(package.hours)
      if (1...least).cover?(price - off)
        raise PromoCodes::Refused, "#{code.code} would bring this package under #{Copy.money(least)}, the lowest price a " \
                                   "#{package.hours}-hour package can have, so it can't be used here."
      end

      new(code: code, price_cents: price, off_cents: off)
    end

    # What the student pays.
    def due_cents = price_cents - off_cents
  end
end
