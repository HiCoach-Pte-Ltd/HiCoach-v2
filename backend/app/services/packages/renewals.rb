module Packages
  # What the card pays for packages that renew while lessons take `minutes` of credit, the renewed packages' own
  # credit counted in, for a page that says it before the lessons are asked for. batches: Credits.open_batches, which
  # are taken in that order.
  #
  # With one package the payments are known. They often aren't when two packages renew, or when a weekly lesson's
  # payer has other credit that lasts longer than the package bought next, and its first weeks may not all be made at
  # once: which credit a lesson then takes depends on when the coach accepts, on which day each week's lesson is made,
  # and on which renewal is paid first. The page then says the most it can be.
  class Renewals
    Batch = Data.define(:left, :expires_on, :price_cents, :minutes, :lasts_days)

    # taken_until: the last day the lessons take their credit (a weekly lesson's first weeks are made by its first day);
    # nil when they take it as they are asked for. at_once: they all take it in the same moment, so a package bought
    # meanwhile never goes before what is left of the credit there is now.
    def initialize(batches, minutes, now:, taken_until: nil, at_once: taken_until.nil?)
      @minutes = minutes
      @today = Credits.today(now)
      @taken_until = taken_until
      @at_once = at_once
      @batches = Payments.on? ? batches.map { read(_1, now) } : []
    end

    # What the card pays each time, in cents, with the credit taken in the order it stands; exact when known?.
    def each_cents
      @each_cents ||= begin
        queue = @batches.dup
        minutes = @minutes
        taken = []
        while (batch = queue.shift) && (minutes -= batch.left) >= 0
          next unless batch.price_cents

          taken << batch.price_cents
          queue << batch.with(left: batch.minutes)
        end
        taken
      end
    end

    def known?
      return false if lapsing.positive? || most_cents != each_cents.sum

      # Of two packages, which one renews again isn't known, only that each does once its credit now is used up.
      renewing.size < 2 || each_cents.size < 2 || (@at_once && each_cents.size <= renewing.size)
    end

    # The minutes the credit there is now doesn't reach, which the first renewed package's credit then pays for
    # (Credits::TopUp). Only for lessons that take their credit as they are asked for (no taken_until).
    def beyond_minutes = [ @minutes - @batches.sum(&:left), 0 ].max

    # Whether more than one package renews.
    def several? = renewing.many? && each_cents.many?

    # The most the card can pay in all.
    def most_cents = @most_cents ||= (0..lapsing).map { most_from(@batches.drop(_1)) }.max

    private

    def read(batch, now)
      purchase = batch.package_purchase
      Batch.new(left: batch.left_minutes, expires_on: batch.expires_on, minutes: purchase&.minutes, lasts_days: purchase&.package && (purchase.package.expiry_weeks * 7),
                price_cents: purchase && Renew.new(purchase, now: now).price_when_used_up_cents)
    end

    def renewing = @batches.select(&:price_cents)

    # How many of the batches, the soonest to expire, may be gone before the lessons take them.
    def lapsing = @taken_until ? @batches.count { _1.expires_on < @taken_until } : 0

    # The credit there is now is taken in its order. A package bought meanwhile goes before what is left of it only
    # when it expires sooner; among packages bought, any may be next.
    def most_from(batches)
      minutes = @minutes
      paid = most = 0
      renewed = []
      batches.each_with_index do |batch, index|
        break if (minutes -= batch.left).negative?

        if batch.price_cents
          paid += batch.price_cents
          renewed << batch
        end
        later = batches[index + 1]
        most = [ most, paid + most_again(later ? renewed.select { goes_before?(_1, later) } : renewed, minutes, {}) ].max
      end
      most
    end

    def goes_before?(renewed, later) = !@at_once && @today + renewed.lasts_days < later.expires_on

    # The most that buying any of these packages again can cost while lessons use up `minutes` more.
    def most_again(renewing, minutes, known)
      known[minutes] ||= renewing.select { _1.minutes <= minutes }.map { _1.price_cents + most_again(renewing, minutes - _1.minutes, known) }.max || 0
    end
  end
end
