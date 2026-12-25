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

  # How long an hour past its last day lasts when the coach cancels the lesson it was booked with in time, from the day of
  # the cancellation (Joshua, M158).
  KEPT_LASTS = 4.weeks
  KEPT_SOURCE = "coach_cancelled".freeze
  # The cancellations that are the coach's: one lesson or later ones cancelled, a holiday, and a coach who didn't show up.
  KEPT_REASONS = %w[coach coach_holiday coach_no_show].freeze

  def self.kept_until(cancelled_at) = today(cancelled_at) + KEPT_LASTS

  # The same for a cancellation of this reason; nil when an hour past its last day doesn't come back.
  def self.kept_until_for(reason, cancelled_at) = (kept_until(cancelled_at) if KEPT_REASONS.include?(reason))

  # The last day credit added at `added_at` can be booked with.
  def self.given_back_expires_on(added_at) = today(added_at) + GIVEN_BACK_LASTS

  # The batches with something left to book with, the one that expires soonest first.
  def self.open_batches(payer_id:, coach_profile_id:, sport_id:, now:)
    with_some_left(CreditBatch.of(payer_id: payer_id, coach_profile_id: coach_profile_id, sport_id: sport_id), now)
  end

  # The same for every coach and sport the payer has credit with, in one go: for a page that lists them all.
  def self.open_batches_with_all_coaches(payer_id:, now:) = with_some_left(CreditBatch.where(payer_id: payer_id), now)

  def self.with_some_left(batches, now) = batches.bookable(today(now)).includes(:credit_uses).select { _1.left_minutes.positive? }
  private_class_method :with_some_left

  def self.balance(payer_id:, coach_profile_id:, sport_id:, now:)
    balance_of(open_batches(payer_id: payer_id, coach_profile_id: coach_profile_id, sport_id: sport_id, now: now))
  end

  # What is left to book with of this package, however often the payer bought it.
  def self.package_balance(package, payer, now:)
    balance_of(with_some_left(CreditBatch.where(payer: payer, package_purchase: PackagePurchase.paid.where(package: package)), now))
  end

  # The balance of batches already read, as open_batches gives them.
  def self.balance_of(batches)
    first_day = batches.first&.expires_on
    Balance.new(minutes: batches.sum(&:left_minutes), expires_on: first_day,
                expiring_minutes: batches.select { _1.expires_on == first_day }.sum(&:left_minutes))
  end

  # "1 h of the credit that came back now pays for your coming lessons, in place of your card.": said right after these
  # lessons were cancelled, when it went to lessons already booked (TopUp), so there is less to book with than the
  # lesson says was left. Nil when none did, and for the parent who doesn't pay. What was left is kept with the last
  # lesson whose credit moved, before any went.
  def self.moved_line(lessons, user, now:)
    lesson = lessons.reverse.find { _1.reload.credit_left_minutes } or return
    return if lesson.payer_id != user.id

    whose = { payer_id: lesson.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id }
    moved = lesson.credit_left_minutes - balance(**whose, now: now).minutes
    "#{Copy.duration(moved)} of the credit that came back now pays for your coming lessons, in place of your card." if moved.positive?
  end

  # What becomes of the credit a booked lesson reserved if it is cancelled free (Settle, which gives it back with the
  # last day it always had): back, the Balance the payer can book with again; and expired_minutes, past their last
  # day expired_on, which can't be booked with any more. Credit of a package whose payment the payer's bank took back
  # is taken as it comes free (Packages::Chargeback), and so is weather credit of a lesson that isn't paid
  # (AfterPayment), so they are in neither.
  Freed = Data.define(:back, :expired_minutes, :expired_on)
  # What it reads of a lesson's credit uses, for a list of lessons to load at once.
  FREED_READS = { credit_batch: { package_purchase: :card_disputes } }.freeze

  def self.freed_by_cancelling(lesson, now:)
    uses = lesson.credit_uses
    uses = uses.includes(FREED_READS) unless uses.loaded?
    uses = uses.select(&:reserved?)
    # Sample data has the minutes on the lesson and no uses (Settle).
    return Freed.new(back: Balance.new(lesson.reserved_credit_minutes, nil, 0), expired_minutes: 0, expired_on: nil) if uses.empty?

    expired, open = uses.partition { _1.credit_batch.expires_on < today(now) }
    open.reject! { taken_once_free?(_1) }
    first_day = open.map { _1.credit_batch.expires_on }.min
    Freed.new(back: Balance.new(open.sum(&:minutes), first_day, open.select { _1.credit_batch.expires_on == first_day }.sum(&:minutes)),
              expired_minutes: expired.sum(&:minutes), expired_on: expired.map { _1.credit_batch.expires_on }.max)
  end

  # The same for the coach's screens, as clauses: "1 h of credit goes back to Lisa's credits", "Lisa's 1 h of credit for
  # the lesson doesn't go back, because it has expired", or both for part of it. Nothing when no credit was reserved.
  # kept_until: the coach is the one who cancels, so what has expired goes back as well, to book with until then.
  def self.back_clauses(back_minutes, expired_minutes, payer, kept_until: nil)
    back = "#{Copy.credits(back_minutes)} goes back to #{payer}'s credits" if back_minutes.positive?
    return [ back ].compact unless expired_minutes.positive?

    if kept_until
      kept = back ? "the other #{Copy.duration(expired_minutes)} goes back too" : "#{Copy.credits(expired_minutes)} goes back to #{payer}'s credits"
      return [ back, "#{kept}, to book with until #{Copy.day(kept_until)}" ].compact
    end
    left = back ? "the other #{Copy.duration(expired_minutes)}" : "#{payer}'s #{Copy.credits(expired_minutes)}"
    [ back, "#{left} doesn't go back, because it has expired" ].compact
  end

  # For the student, after "Nothing is charged." for lessons cancelled free: "Your 1 h of credit for the lesson doesn't come
  # back: it expired on 8 Dec." part: some of it did come back, "The other 30 min doesn't come back: it expired on 8 Dec."
  # payer: the first name of the parent who pays, for the other parent, who reads no dates (as Student::CancelPage says it).
  # Nil when none of it had passed its last day. When the coach cancelled, it does come back: "Your 1 h of credit for the
  # lesson comes back, to book with until 9 Jan.", and only "comes back." once a booked lesson uses it.
  # Nil too for what a removed coach pays back as money: package_paid_back says that. "Your 1 h of credit for the lesson can't
  # be used: Daniel is no longer on HiCoach." once the coach who cancelled is removed, for an hour that nobody paid for.
  def self.gone_line(lessons, now:, part: false, payer: nil)
    gone = lessons.flat_map do |lesson|
      ended = lesson.cancellation&.cancelled_at or next []
      lesson.credit_uses.select { _1.returned? && _1.credit_batch.expires_on < today(ended) && !Packages::PayBack.goes_back?(_1) }
    end
    return if gone.empty?

    length = gone.sum(&:minutes)
    credit = part ? "The other #{Copy.duration(length)}" : "#{payer ? "#{payer}'s" : 'Your'} #{Copy.credits(length)} for the #{'lesson'.pluralize(lessons.size)}"
    given = CreditBatch.where(lesson: lessons, source: KEPT_SOURCE).includes(:credit_uses).to_a
    coach = lessons.first.coach_profile
    # What of it was still there to book with when the coach was removed.
    there = coach.removed_at ? given.select { _1.expires_on >= today(coach.removed_at) } : []
    money, credit_only = there.partition { Packages::PayBack.kept_as_money?(_1) }
    left = credit_only.select { _1.paid_back_minutes.zero? }.sum(&:left_minutes)
    if left.positive?
      return "#{payer ? "#{payer}'s" : 'Your'} #{Copy.credits(left)} for the #{'lesson'.pluralize(lessons.size)} can't be used: #{Copy.first_name(coach.user.name)} is no longer on HiCoach."
    end
    return if money.any?

    kept = given.select { _1.paid_back_minutes.zero? }
    if kept.any?
      # Some of it can have gone to a lesson already booked (TopUp): then it isn't there to book with.
      free = ", to book with#{" until #{expiry_day(kept.map(&:expires_on).max, now)}" unless payer}" if kept.all? { _1.left_minutes == _1.minutes }
      return "#{credit} comes back#{' too' if part}#{free}."
    end

    "#{credit} doesn't come back: #{payer ? 'it has expired' : "it expired on #{expiry_day(gone.map { _1.credit_batch.expires_on }.max, now)}"}."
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
  # has taken back, which takes it as it comes free (Packages::Chargeback). A lesson from the old app, and sample data,
  # has the minutes on the lesson and no uses (Settle).
  def self.back_minutes(lesson, on:)
    uses = lesson.credit_uses
    uses = uses.includes(FREED_READS) unless uses.loaded?
    return lesson.reserved_credit_minutes if uses.empty?

    uses.select { %w[reserved returned].include?(_1.status) }
        .reject { _1.credit_batch.expires_on < on || taken_once_free?(_1) }
        .sum(&:minutes)
  end

  # Whether this credit is taken as it comes free: its package's whole payment is with the payer's bank. A dispute of
  # part of the payment takes no credit (Packages::Chargeback).
  def self.taken_by_bank?(use) = use.credit_batch.package_purchase&.card_disputes&.any? { Packages::Chargeback.taking?(_1) }

  # Of the credit a lesson cancelled free gave up on that day, the uses the payer's bank has taken with the payment for it.
  def self.uses_with_bank(lesson, on:) = lesson.credit_uses.select { _1.returned? && _1.credit_batch.expires_on >= on && taken_by_bank?(_1) }

  # For who paid: "Your 1 h of unused credit can't be booked: your bank took back the payment for the package.", as Your
  # packages says it (Student::App::PackagesScreen). Nil when the bank has none of the lesson's credit.
  def self.bank_line(lesson)
    return unless lesson.cancellation && Settle.gone_back?(lesson)

    uses = uses_with_bank(lesson, on: today(lesson.cancellation.cancelled_at))
    paid_for = uses.all? { _1.credit_batch.package_purchase.package? } ? "the package" : "it"
    "Your #{Copy.duration(uses.sum(&:minutes))} of unused credit can't be booked: your bank took back the payment for #{paid_for}." if uses.any?
  end

  # What the payer could book with right after a lesson that gave so many minutes back. Nil when that is less than those
  # minutes: the bank had the package's payment then and took them, and has given them back since (Packages::Chargeback).
  # shortcut: with other credit left then, "3 left" still leaves them out; keep when a dispute gave back to say it there.
  def self.left_then(lesson, back_minutes)
    left = lesson.credit_left_minutes
    left unless left && left < back_minutes
  end

  def self.taken_once_free?(use)
    batch = use.credit_batch
    taken_by_bank?(use) || (batch.source == "weather" && AfterPayment.unpaid?(batch.lesson, now: Time.current))
  end

  # Whether some of the credit of a lesson cancelled free at that time is from a package and past its last day: the coach is
  # then paid for it as for any credit that runs out (Packages::Earn.expired).
  def self.expired_pays_coach?(lesson, on:)
    lesson.credit_uses.any? { _1.credit_batch.package_purchase_id && _1.credit_batch.expires_on < today(on) && !taken_by_bank?(_1) }
  end

  # "1 Oct", or "8 Dec 2027" in another year than today's.
  def self.expiry_day(date, now)
    date.strftime(date.year == today(now).year ? "%-d %b" : "%-d %b %Y")
  end
end
