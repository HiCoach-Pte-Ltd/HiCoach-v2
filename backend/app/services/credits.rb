# The credit a student has with a coach (spec, "Charging and credits" and "Lesson packages"): what
# is left to book with, and how it is said. Credits::Settle changes it.
module Credits
  ZONE = "Asia/Singapore".freeze
  # Credit given back (weather, a waiver) lasts this long from the day it is added (Recommended,
  # 9 Dec 2026: the same 52 weeks a package has unless the coach changes it).
  GIVEN_BACK_LASTS = 52.weeks

  # What a payer has left with a coach for a sport: the minutes, the first day some of it expires,
  # and how many minutes expire that day.
  Balance = Data.define(:minutes, :expires_on, :expiring_minutes) do
    def none? = minutes.zero?
  end

  def self.today(now) = now.in_time_zone(ZONE).to_date

  # The last day credit added at `added_at` can be booked with.
  def self.given_back_expires_on(added_at) = today(added_at) + GIVEN_BACK_LASTS

  # The batches with something left to book with, the one that expires soonest first.
  def self.open_batches(payer_id:, coach_profile_id:, sport_id:, now:)
    CreditBatch.of(payer_id: payer_id, coach_profile_id: coach_profile_id, sport_id: sport_id)
               .bookable(today(now)).includes(:credit_uses).select { _1.left_minutes.positive? }
  end

  def self.balance(payer_id:, coach_profile_id:, sport_id:, now:)
    batches = open_batches(payer_id: payer_id, coach_profile_id: coach_profile_id, sport_id: sport_id, now: now)
    first_day = batches.first&.expires_on
    Balance.new(minutes: batches.sum(&:left_minutes), expires_on: first_day,
                expiring_minutes: batches.select { _1.expires_on == first_day }.sum(&:left_minutes))
  end

  # "3 h of tennis credit, expires 1 Oct"; "3 h of tennis credit, 1 h expires 1 Oct" when only part
  # of it expires first. The year is said when it isn't this year's: "expires 8 Dec 2027". For the
  # coach, with whose it is: "Lisa has 3 h of tennis credit left, expires 1 Oct". Nil with nothing
  # left.
  def self.line(balance, sport_name:, now:, owner: nil)
    return if balance.none?

    part = "#{Copy.duration(balance.expiring_minutes)} " if balance.expiring_minutes < balance.minutes
    amount = "#{Copy.duration(balance.minutes)} of #{sport_name.downcase} credit"
    "#{owner ? "#{owner} has #{amount} left" : amount}, #{part}expires #{expiry_day(balance.expires_on, now)}"
  end

  # The same in the phone app's fewer words: "3 h of credit until 1 Oct 2027", or "3 h of credit, 1 h until
  # 1 Oct" when only part of it expires first. sport_name: said when the student has credit in several.
  def self.short_line(balance, now:, sport_name: nil)
    part = ", #{Copy.duration(balance.expiring_minutes)}" if balance.expiring_minutes < balance.minutes
    "#{Copy.duration(balance.minutes)} of #{"#{sport_name.downcase} " if sport_name}credit#{part} until #{expiry_day(balance.expires_on, now)}"
  end

  # The minutes a lesson cancelled free gives back to be booked with: what it reserved (or, once it is cancelled,
  # what was returned) from credit that hadn't expired by `on`. Not from a package whose payment the payer's bank
  # has taken back, which takes it as it comes free (Packages::Chargeback).
  def self.back_minutes(lesson, on:)
    CreditUse.where(lesson_id: lesson.id, status: %w[reserved returned]).includes(credit_batch: { package_purchase: :card_disputes })
             .reject { |use| use.credit_batch.expires_on < on || use.credit_batch.package_purchase&.card_disputes&.any?(&:money_taken?) }
             .sum(&:minutes)
  end

  # "1 Oct", or "8 Dec 2027" in another year than today's.
  def self.expiry_day(date, now)
    date.strftime(date.year == today(now).year ? "%-d %b" : "%-d %b %Y")
  end
end
