module Credits
  # Makes a lesson's credit match what has happened to the lesson (spec, "Charging and credits",
  # "What happens to the held amount" and "Lesson packages"). The one place credit is reserved,
  # used, returned and added; it runs whenever a lesson, its cancellation or its weather report is
  # saved, and can be run again at any time.
  #
  # - Booked (waiting for the coach, or confirmed): the lesson reserves its length from the payer's
  #   credit with that coach for that sport, the batch that expires soonest first, as far as the
  #   credit goes. Run again, it reserves credit added since, and gives back what a lesson made shorter
  #   no longer needs. A free lesson reserves nothing. A lesson link reserves when the student confirms it.
  #   Once it is over and has a card payment, only what ends it adds credit to it (Payments::Charge#credit_first, or staff
  #   in SwitchedOff.cover): nobody else knows whether the card is paying at this moment.
  # - Ended, or cancelled with a charge: what was reserved is used. Credit bought in a "Paid per
  #   lesson" package then pays the coach for it (Packages::Earn).
  # - Cancelled free, or declined: what was reserved goes back to its batches, which keep the expiry
  #   they always had. No new credit is given.
  # - A weather cancellation gives the lesson's length as new credit, weather that stops a lesson
  #   gives the time not played, and a waiver gives what the coach chose: each is its own batch,
  #   lasting 52 weeks from the day it was added. Changing a waiver changes its batch, never below
  #   what lessons have already taken from it. The weather's waits until the lesson is paid (AfterPayment).
  # - A lesson that was taught gives what the coach chose to give back (CreditRefund), as a batch
  #   of its own that follows the amount in the same way.
  # - A lesson whose money Airwallex took early (Payments::TakenEarly) reserves no more than the credit it had beside
  #   that money. Cancelled free, or declined, it gives the minutes the money paid for as new credit.
  # - When HiCoach decides a disagreement for the student, the credit that goes back is a batch of its
  #   own, and all of the above is taken back, down to what lessons have taken (Disagreements::GiveBack).
  #
  # Credit that is added, or comes free again, goes at once to the payer's other booked lessons with
  # the coach in the sport, once this is saved (TopUp). Not credit of a package whose payment the
  # payer's bank has taken back: that is taken as it comes free (Packages::Chargeback.follow). Nor credit given back for a
  # lesson whose payment the bank has (Payments::CreditGivenBack.follow), nor weather credit of a
  # lesson that turned out not to be paid (AfterPayment).
  #
  # lessons.reserved_credit_minutes is kept equal to what the lesson's uses take. A lesson with a
  # number there and no uses had it written straight on (sample data and tests from before credit
  # was recorded): it is left as it is.
  class Settle
    # The statuses of a lesson that is booked: it reserves credit.
    BOOKED = %w[confirmed waiting_for_coach].freeze

    # What a booked lesson reserves from the payer's credit: its length, or nothing for a free lesson,
    # a booking that asks for a group class (classes are paid by card), or a lesson the old app took the money for.
    # One whose money has been taken already: what that money doesn't pay for. One a promo code pays the rest of: what it
    # has (held).
    def self.wanted_minutes(lesson, held: lesson.reserved_credit_minutes)
      return 0 if Cancellations::Rules.free?(lesson) || lesson.for_class? || lesson.paid_in_old_app

      taken = Payments::TakenEarly.waiting(lesson) if lesson.persisted?
      return Payments::TakenEarly.credit_beside(taken, lesson, now: Time.current) if taken

      code_pays_the_rest?(lesson, held) ? held : lesson.duration_minutes
    end

    # Whether a promo code already takes off all that `held` minutes of credit leave of the lesson: credit that comes
    # later is then for the payer's other lessons (spec, "Promo codes"). A lesson being made takes the credit there is,
    # as the booking page says: the code takes off what is left after it.
    def self.code_pays_the_rest?(lesson, held)
      return false if lesson.promo_code_id.nil? || lesson.new_record? || lesson.previously_new_record? || held >= lesson.duration_minutes

      Lessons::Payment.new(lesson, now: Time.current, credit: held).then { _1.card_lesson_cents.zero? && _1.promo_off_cents.positive? }
    end

    # What a lesson that is booked would hold once `call` has run, with credit the payer got since. Nothing is written.
    def self.would_hold(lesson, now:)
      uses = CreditUse.where(lesson_id: lesson.id).to_a
      return lesson.reserved_credit_minutes if uses.empty? && lesson.reserved_credit_minutes.positive?

      free = Credits.open_batches(payer_id: lesson.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id, now: now)
                    .reject { _1.lesson_id == lesson.id }.sum(&:left_minutes)
      [ wanted_minutes(lesson, held: uses.sum(&:minutes)), uses.reject(&:returned?).sum(&:minutes) + back_with(uses, kept(lesson), now: now).sum(&:last) + free ].min
    end

    # Whether the credit the lesson held went back to its batches: cancelled free, or declined. The lesson keeps its
    # number (reserved_credit_minutes), so a page that says what it was paid with asks this first.
    def self.gone_back?(lesson)
      lesson.status == "declined" || (lesson.status == "cancelled" && !lesson.cancellation&.charged?)
    end

    # The credit past its last day that the lesson was booked with in time and gets back when it is booked again (a
    # holiday that cancelled it was removed), as [ [ CreditUse, minutes ] ]: what is left of it, when another lesson took
    # part while it was free. A dispute at the payer's bank takes no credit past its last day, so it doesn't matter here:
    # once used, the hour is owed (Packages::Chargeback).
    def self.still_booked(uses, now:)
      past = uses.select { _1.returned? && _1.credit_batch.expires_on < Credits.today(now) }
      past.map { [ _1, [ _1.minutes, _1.credit_batch.left_minutes ].min ] }.select { |_, minutes| minutes.positive? }
    end

    # The credit the lesson gave when it was cancelled (keep_expired).
    def self.kept(lesson) = CreditBatch.where(lesson_id: lesson.id, source: Credits::KEPT_SOURCE).to_a

    # Of still_booked, what the lesson has again: not what another lesson has taken from the credit it gave, or what of that went
    # back as money, nor what came back as credit of its own because the coach cancelled another lesson that had it since
    # (keep_expired).
    def self.back_with(uses, kept, now:)
      taken = kept.select { Packages::Kept.gone?(_1) }.map(&:kept_from_id)
      still_booked(uses, now: now).group_by { |use, _| Packages::Kept.purchase_id(use.credit_batch) }.except(*taken).flat_map do |purchase_id, past|
        room = past_minutes(past.first.first.credit_batch, purchase_id, except: kept, now: now)
        past.filter_map do |use, minutes|
          part = minutes.clamp(0, [ room, 0 ].max)
          room -= part
          [ use, part ] if part.positive?
        end
      end
    end

    # The minutes past their last day, of one package or of all credit given back, that nobody holds and that didn't come
    # back as credit of its own.
    # shortcut: credit given back is counted together, so some that ran out unused can hide an hour that came back; count
    # it per batch if that is ever seen.
    def self.past_minutes(batch, purchase_id, except:, now:)
      all = CreditBatch.of(payer_id: batch.payer_id, coach_profile_id: batch.coach_profile_id, sport_id: batch.sport_id)
                       .where.not(id: except.map(&:id)).includes(:credit_uses).select { Packages::Kept.purchase_id(_1) == purchase_id }
      all.select { _1.expires_on < Credits.today(now) }.sum(&:left_minutes) - all.select { _1.source == Credits::KEPT_SOURCE }.sum(&:minutes)
    end
    private_class_method :past_minutes

    # What the payer can still book with right after the lesson's credit was used or given back, kept with the lesson
    # because it says so from then on ("1 credit used, 9 left"; Credits::Said) and later changes must not move it. It is
    # before the credit that came free goes to the payer's other lessons (TopUp).
    def self.keep_what_is_left(lesson, now:)
      left = Credits.balance(payer_id: lesson.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id, now: now)
      lesson.update_columns(credit_left_minutes: left.minutes)
    end

    # Which of the payer's batches so many minutes of a lesson come out of, and how many of each, in the order of the
    # batches. Credit given back for this very lesson is for another one: weather that stops a lesson is still charged in full.
    def self.shares(lesson, batches, minutes)
      batches.reject { _1.lesson_id == lesson.id }.filter_map do |batch|
        part = [ batch.left_minutes, minutes ].min
        minutes -= part
        [ batch, part ] if part.positive?
      end
    end

    # deciding: HiCoach decides now what goes back for the lesson (Disagreements::GiveBack).
    def initialize(lesson, now:, at_the_end: false, deciding: false)
      @lesson = lesson
      @now = now
      @at_the_end = at_the_end
      @deciding = deciding
    end

    def call
      # First, and for a lesson link nobody confirmed, or another login did: the money is its own payer's.
      taken = Payments::TakenEarly.unspent(@lesson) if state
      if taken && (state == :back || Payments::TakenEarly.anothers?(taken, @lesson))
        Payments::TakenEarly.to_credit(taken, now: @now)
        @changed = true unless Payments::TakenEarly.anothers?(taken, @lesson)
      end
      Payments::TakenEarly.take_back(@lesson, now: @now) if state == :booked
      # The payments changed as rows of their own. The lesson in hand can have them loaded from before (CancelByCoach.shown),
      # and what tells the student of it reads them there.
      @lesson.card_payments.reset
      return if @lesson.payer_id.nil?

      CreditBatch.transaction do
        bought = uses.filter_map { Packages::Kept.purchase_id(_1.credit_batch) }.uniq
        given_for = uses.filter_map { _1.credit_batch.lesson_id }.uniq
        lenders = uses.filter_map { _1.credit_batch.lesson_id if _1.credit_batch.source == "weather" }.uniq
        case state
        when :booked
          reserve
          PromoCodes::Uses.settle(@lesson, now: @now)
        when :used then uses.select(&:reserved?).each { use!(_1) }
        when :back then uses.select(&:reserved?).each { give_up(_1) }
        end
        keep_expired if state == :back
        give_back
        # Credit of a package whose payment the payer's bank has taken back is taken as it comes free,
        # and owed for once it is used.
        Packages::Chargeback.follow(bought, now: @now)
        Payments::CreditGivenBack.follow(given_for, now: @now) if @freed && given_for.any?
        if @freed && lenders.any?
          lenders.each { AfterPayment.settle(_1) }
          read_minutes_again
        end
        self.class.keep_what_is_left(@lesson, now: @now) if @changed
        TopUp.soon(@lesson) if @freed
      end
    end

    private

    def state
      case @lesson.status
      when *BOOKED then :booked
      when "completed" then :used
      when "declined" then :back
      when "cancelled" then cancellation&.charged? ? :used : :back
      end
    end

    # Read afresh: the lesson in hand may have been loaded before they were written.
    def cancellation = @cancellation ||= Cancellation.find_by(lesson_id: @lesson.id)
    def weather_report = @weather_report ||= WeatherReport.find_by(lesson_id: @lesson.id)
    def credit_refund = @credit_refund ||= CreditRefund.find_by(lesson_id: @lesson.id)
    def uses = @uses ||= CreditUse.where(lesson_id: @lesson.id).includes(:credit_batch).to_a

    def use!(credit_use)
      credit_use.update!(status: "used")
      @changed = true
      Packages::Earn.used(credit_use, @lesson, now: @now)
    end

    def give_up(credit_use)
      credit_use.update!(status: "returned")
      @freed = @changed = true
    end

    # The coach cancelled, and credit the lesson was booked with in time has passed its last day: the payer gets those
    # minutes as credit of its own, to book with until Credits.kept_until. No package is behind it, as with a waiver: the
    # coach is paid for the hour once, as expired (Packages::Earn.expired). While the payer's bank has the package's money
    # it can't be booked with (Packages::Kept).
    #
    # One for each package the hours came from, so each follows its own.
    #
    # shortcut: a lesson cancelled, on again and cancelled again gives it once, unless none of it was used in between.
    # Matters only when other expired credit of the same package paid for it the second time.
    def keep_expired
      return unless cancellation && Credits::KEPT_REASONS.include?(cancellation.reason)

      day = Credits.today(cancellation.cancelled_at)
      gone = uses.select { _1.returned? && _1.credit_batch.expires_on < day }.group_by { Packages::Kept.purchase_id(_1.credit_batch) }
      gone.except(*kept.map(&:kept_from_id)).each do |purchase_id, parts|
        minutes = parts.sum(&:minutes)
        CreditBatch.create!(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id, sport_id: @lesson.sport_id, lesson: @lesson,
                            source: Credits::KEPT_SOURCE, kept_from_id: purchase_id, minutes: minutes, added_at: cancellation.cancelled_at,
                            expires_on: Credits.kept_until(cancellation.cancelled_at),
                            paid_back_minutes: Packages::Kept.with_bank?(purchase_id) ? minutes : 0)
        @freed = true
      end
    end

    def kept = self.class.kept(@lesson)

    # The lesson is on again: the credit it gave ends, and the lesson has what it was booked with. Not what another lesson
    # has taken, or what went back as money: this one doesn't get that a second time. One that was
    # cancelled too no longer says it was paid with it.
    def take_again
      gave = kept
      self.class.back_with(uses, gave, now: @now).each { |use, minutes| use.update!(status: "reserved", minutes: minutes) }
      gave.reject { Packages::Kept.gone?(_1) }.each do |batch|
        forget_returned(batch)
        batch.destroy!
      end
    end

    def reserve
      read_minutes_again
      return if uses.empty? && @lesson.reserved_credit_minutes.positive?

      # Credit that went back while the lesson was cancelled is reserved afresh, if it is still there.
      # What it had is read first, as in would_hold: take_again can leave it less, and a promo code can pay the rest of that.
      had = uses.sum(&:minutes)
      take_again
      wanted = self.class.wanted_minutes(@lesson, held: had)
      uses.select(&:returned?).each(&:destroy!)
      uses.reject!(&:destroyed?)
      held = uses.sum(&:minutes)
      held -= let_go(held - wanted) if held > wanted
      held += take(wanted - held) if held < wanted && (@at_the_end || !card_is_paying?)
      @lesson.update_columns(reserved_credit_minutes: held) if @lesson.reserved_credit_minutes != held
      # A request that took the last of a package renews it once the coach accepts (Packages::Renew).
      uses.map(&:credit_batch).uniq.each { renew_soon(_1) } if @lesson.saved_change_to_status == %w[waiting_for_coach confirmed]
    end

    # What was taken back is off this lesson too (forget_returned), and the one in hand says it: a holiday taken off brings
    # its lessons back one after another, all read before the first.
    def read_minutes_again
      return if @lesson.reserved_credit_minutes.zero?

      @lesson.update_columns(reserved_credit_minutes: Lesson.where(id: @lesson.id).pick(:reserved_credit_minutes))
    end

    # Money taken early has its own part of the lesson, and credit the rest (wanted_minutes). What has become credit, or went
    # back to the card, isn't paying for it: a lesson charged after all (Disagreements::ChargeAfterAll) has its credit at once.
    def card_is_paying?
      @lesson.ends_at <= @now && Payments::TakenEarly.waiting(@lesson).nil? &&
        CardPayment.where(lesson_id: @lesson.id).where.not(status: %w[failed released credited returned]).exists?
    end

    # Takes up to `minutes` from the payer's batches, soonest expiry first. The batches are locked,
    # so two lessons booked at once can't both take the same credit. Returns the minutes taken.
    def take(minutes)
      batches = CreditBatch.of(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id, sport_id: @lesson.sport_id)
                           .bookable(Credits.today(@now)).lock.to_a
      self.class.shares(@lesson, batches, minutes).sum do |batch, part|
        use = uses.find { _1.credit_batch_id == batch.id }
        if use then use.update!(minutes: use.minutes + part)
        else uses << CreditUse.create!(credit_batch: batch, lesson: @lesson, minutes: part, status: "reserved")
        end
        renew_soon(batch) if batch.left_minutes - part <= Packages::Renew::NOTICE_MINUTES
        part
      end
    end

    # A package nearly used up is told about, or renewed, once this is saved (Packages::Renew).
    def renew_soon(batch)
      return unless batch.from_package?

      ActiveRecord.after_all_transactions_commit { RenewPackageJob.perform_later(batch.package_purchase_id) }
    end

    # Gives `minutes` back, to the batch that expires last first. Returns the minutes given back.
    def let_go(minutes)
      back = 0
      uses.sort_by { [ _1.credit_batch.expires_on, _1.credit_batch.added_at, _1.credit_batch_id ] }.reverse_each do |use|
        part = [ use.minutes, minutes - back ].min
        part == use.minutes ? use.destroy! : use.update!(minutes: use.minutes - part)
        @freed = true
        back += part
        break if back == minutes
      end
      uses.reject!(&:destroyed?)
      back
    end

    # The credit the lesson's cancellation or weather report gives the payer: one batch for what the
    # rules give, one for what the coach waived. A lesson that was taught has one for what the coach
    # gave back (CreditRefund).
    def give_back
      decided = Disagreement.find_by(lesson_id: @lesson.id, outcome: "refunded")
      grant("decision", decided.refunded_credit_minutes, decided.decided_at) if decided
      # What was given before is taken back once, as it is decided. What other lessons had of it then came off the decision, so
      # it stays the payer's, also when such a lesson is cancelled and it comes free.
      return if decided && !@deciding

      given = decided ? [] : [ cancellation, weather_report ].compact
      grant("weather", weather_minutes(given), weather_added_at(given))
      grant("waiver", given.sum { _1.waived_minutes.to_i }, given.filter_map(&:waived_at).min)
      grant("refund", decided ? 0 : credit_refund&.waived_minutes.to_i, credit_refund&.waived_at)
    end

    def weather_minutes(given)
      minutes = given.sum(&:rules_credit_back_minutes)
      minutes.positive? && AfterPayment.unpaid?(@lesson, now: @now) ? 0 : minutes
    end

    # When the weather was reported, or when a lesson that was owed for was paid.
    def weather_added_at(given)
      [ given.filter_map { _1.try(:cancelled_at) || _1.try(:reported_at) }.min, AfterPayment.paid_at(@lesson) ].compact.max
    end

    def grant(source, minutes, added_at)
      batch = CreditBatch.find_by(lesson_id: @lesson.id, source: source)
      if batch
        forget_returned(batch) if minutes.zero?
        minutes = [ minutes, batch.taken_minutes ].max
        @freed ||= minutes > batch.minutes
        @changed ||= minutes != batch.minutes
        if minutes.zero? then batch.destroy!
        elsif batch.minutes != minutes then batch.update!(minutes: minutes)
        end
      elsif minutes.positive?
        added_at ||= @now
        CreditBatch.create!(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id, sport_id: @lesson.sport_id,
                            lesson: @lesson, source: source, minutes: minutes, added_at: added_at,
                            expires_on: Credits.given_back_expires_on(added_at))
        @freed = @changed = true
      end
    end

    # What cancelled lessons had given back to credit that is all taken back now: it isn't theirs to say or, booked
    # again, to be paid with.
    def forget_returned(batch)
      batch.credit_uses.select(&:returned?).each do |use|
        use.lesson.update_columns(reserved_credit_minutes: [ use.lesson.reserved_credit_minutes - use.minutes, 0 ].max)
        batch.credit_uses.destroy(use)
      end
    end
  end
end
