module Packages
  # Buying a package by PayNow (spec, "PayNow at package checkout"): the student pays a QR code Airwallex makes
  # for this one payment, from their bank's app. It is Buy with these differences:
  #
  # - No saved card is needed. The package renews by itself only when there is one, since a renewal is
  #   charged to it (spec, "Auto-renew").
  # - Airwallex takes the money at once: nothing is held, and nothing is left for HiCoach to take. So the
  #   purchase is paid as soon as Airwallex says SUCCEEDED (Buy.settle, Buy.taken), whether the page, a new
  #   press, Airwallex's message or the hourly check asks first. Money that reaches a try given up earlier
  #   goes back in full (Buy.send_back), to the bank account it came from.
  # - Not with a promo code: when a code's use counts for a PayNow payment isn't decided (docs/roadmap.md).
  #
  # finish is Buy's own: it reads the kind of payment off the purchase, not off the class.
  class PayNow < Buy
    def initialize(link, user, now:, auto_renew: true, **rest)
      super(link, user, now: now, auto_renew: auto_renew && !user.usable_card(Credits.today(now)).nil?, **rest)
    end

    # What Airwallex's form needs to show the code, as Buy#start.
    def start
      refuse("paynow_unavailable") unless Payments.paynow?
      refuse("paynow_promo_code") if @promo
      super
    end

    private

    def snapshot(quote) = super.merge(paynow: true)
  end
end
