module Packages
  # A package is about to be bought, and lessons the payer has booked on their card take its credit as it arrives
  # (Credits::TopUp), after what they still owe that coach (PayOwed). When that is all of it, a package that renews by
  # itself renews in the same minute, and again while the newest is all taken. This says so before they pay (spec,
  # "Charging and credits", 6). It decides nothing: Renew does, one package at a time.
  module RenewsAgain
    # words: what is said, below; nil when nothing is. shown: the same to compare a press with, the cents, "soon" before
    # them while it only can ("15000", "soon15000"; "0" for nothing).
    Said = Data.define(:words, :shown)
    NOTHING = Said.new(words: nil, shown: "0")

    # "it renews at once: another S$150 is taken from your card, as your coming lessons use all of its credit.", to end a
    # sentence with. A renewal is at the full price. "up to" while one of the lessons, or a weekly lesson, waits for the
    # coach, as a package renews only once they accept, or while something is owed, which their card may pay first.
    def self.call(package, payer, now:)
      return NOTHING unless payer && Payments.on? && payer.usable_card(Credits.today(now))

      booked = booked_minutes(package, payer, now)
      owed = owed_minutes(package, payer, now)
      asked = asked_weekly_minutes(package, payer, now)
      times = (booked.values.sum + owed + asked) / (package.hours * 60)
      return NOTHING if times.zero?

      more = Copy.money(times * package.price_cents)
      soon = owed.positive? || asked.positive? || booked.keys.any? { _1.status == "waiting_for_coach" }
      words =
        if soon
          "it can renew soon: up to #{more} more is taken from your card, as #{'what you still owe and ' if owed.positive?}your coming lessons can use all of its credit."
        elsif times == 1 then "it renews at once: another #{more} is taken from your card, as your coming lessons use all of its credit."
        else "it renews at once: another #{more} is taken from your card for #{times} more packages, as your coming lessons use all of their credit."
        end
      Said.new(words: words, shown: "#{'soon' if soon}#{times * package.price_cents}")
    end

    # The lessons TopUp gives credit to, each with the minutes no credit pays for yet.
    def self.booked_minutes(package, payer, now)
      Lesson.where(payer: payer, coach_profile_id: package.coach_profile_id, sport_id: package.sport_id, status: Credits::Settle::BOOKED)
            .where("ends_at > ?", now).to_h { [ _1, Credits::Settle.wanted_minutes(_1) - _1.reserved_credit_minutes ] }
            .select { |_, minutes| minutes.positive? }
    end

    # A weekly lesson the coach hasn't accepted yet has no lessons, and keeps no credit: the weeks that accepting it makes
    # at once, less the credit the payer has already.
    def self.asked_weekly_minutes(package, payer, now)
      with = { coach_profile_id: package.coach_profile_id, sport_id: package.sport_id }
      asked = RecurringSeries.where(payer: payer, status: "waiting_for_coach", **with).reject(&:for_class?)
                             .sum { Series::Extend.new(_1, now: now, links_take_time: false).weeks_to_make.size * _1.duration_minutes }
      return 0 if asked.zero?

      [ asked - Credits.balance(payer_id: payer.id, now: now, **with).minutes, 0 ].max
    end

    # Nothing for a package bought by hand: what is owed is paid before it (PackageLinks::Page#owes?). Nor for a lesson that
    # owes only its distance charge, as a promo code pays the rest, or that HiCoach let part of go: credit doesn't pay those (PayOwed).
    def self.owed_minutes(package, payer, now)
      UnpaidCharge.owing.where(payer: payer, covered_at: nil).joins(:lesson).includes(:lesson)
                  .where(lessons: { coach_profile_id: package.coach_profile_id, sport_id: package.sport_id, let_go_cents: 0 })
                  .sum do |charge|
        credit = Lessons::Payment.new(charge.lesson, now: now).credit_minutes
        Credits::Settle.code_pays_the_rest?(charge.lesson, credit) ? 0 : charge.lesson.duration_minutes - credit
      end
    end
    private_class_method :booked_minutes, :asked_weekly_minutes, :owed_minutes
  end
end
