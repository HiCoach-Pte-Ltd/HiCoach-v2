module Student
  # The student's or parent's side of a person closing their own account (spec, "A student or parent
  # who leaves", built 22 Dec 2026). Identity::CloseAccount decides the closing, for the whole login;
  # this says what is outstanding for someone who books and pays, what closing does to their things,
  # and what staff are told after.
  #
  # Every rule here is Recommended: Claude's choice, 22 Dec 2026, for Joshua to change (the spec
  # lists each one), and all but the end of unused credit (ends_credit, below) are on the side that moves no money:
  # nothing is paid back, charged or cancelled for them by closing. The person is told what to finish and can't close yet.
  #
  # What is theirs is what the login pays for, and what its own learner has (as SwitchedOff::Booked
  # reads it). A child's lesson another parent booked is that parent's, and stays.
  #
  # ends_credit: the person was shown what becomes of their unused credit and gives it up (credit_lines), so that they can
  # close their account without writing to HiCoach. It then ends as if its last day had come. An app from before that sends
  # nothing, and there unused credit stops the closing.
  #
  # Children: closing shuts one login and deletes no child's profile. A child stays on their lessons.
  # One with another parent linked (ParentLinks) stays on that parent's account; one without can no
  # longer be opened by anyone, and that child's birth year is deleted (Children.forget_birth_years).
  # Who pays is not changed: whoever books pays, as before.
  class CloseAccount
    Item = Identity::CloseAccount::Item
    # Before where each thing is dealt with, for a login that also has coach screens.
    SCREENS = "Student screens".freeze
    LESSONS = "/my/lessons".freeze
    HOURS = Disagreements::HOURS

    # A person who closed their account holds unused credit: it reached them after closing, or its coach's
    # account was off when they closed. They can't book with it, and nothing pays it back. Reported every hour until staff
    # have settled it.
    class CreditLeft < StandardError; end

    # Something only staff can settle for a student or parent who closed their account, in staff's words.
    ForStaff = Data.define(:user, :line)

    # Every hour (Identity::CloseAccount.sweep). A package link made for someone as they closed is
    # cancelled, and HiCoach is told of each closed account that holds unused credit.
    def self.sweep(now:)
      links(Identity::Access.closed.select(:id)).update_all(cancelled_at: now, updated_at: now)
      credit_left(now).each_key do |user|
        Rails.error.report(CreditLeft.new("A person who closed their account holds unused credit. Settle it with them by hand."),
                           handled: true, context: { closed_student: "User #{user.id}" })
      end
    end

    # What the hourly run can't settle, for the admin Payouts page (beside Coach::CloseAccount.for_staff):
    # the closed accounts that hold unused credit, those whose saved card Airwallex hasn't removed yet,
    # and those with a lesson or class that nothing charges any more (closing waits for each charge, so
    # only one that came back later is here: a disagreement decided after they had gone). A list of
    # ForStaff, by name.
    def self.for_staff(now:)
      credit = credit_left(now).map do |user, batches|
        ForStaff.new(user: user, line: "Unused: #{with_coaches(batches)}. It can't be booked with, and nothing pays it back by itself: settle it by hand.")
      end
      cards = PaymentCard.permitted.where(user_id: Identity::Access.closed.select(:id)).includes(user: :coach_profile).map do
        ForStaff.new(user: _1.user, line: "The saved card (#{_1.label}) isn't removed at Airwallex yet. HiCoach tries again every hour, and never charges it.")
      end
      unasked = Payments::LostPermissions.left(Identity::Access.closed).where(card_permissions_ended_at: nil)
                                         .where.not(id: PaymentCard.permitted.select(:user_id)).includes(:coach_profile).map do
        ForStaff.new(user: _1, line: "Airwallex couldn't be asked yet whether it still has a card of theirs. HiCoach tries again every hour, and never charges it.")
      end
      charges = SwitchedOff.not_charged_payers(Identity::Access.closed, now: now).includes(:coach_profile).filter_map do |user|
        cents = SwitchedOff.not_charged(user, now: now).sum { _1[:cents] }
        next if cents.zero?

        ForStaff.new(user: user, line: "#{Copy.money(cents)} for a lesson or class isn't charged, and won't be. " \
                                       "HiCoach can pay the coach: open their page, under Account.")
      end
      (credit + cards + unasked + charges).sort_by { _1.user.name.downcase }
    end

    # { the closed account => its batches of unused credit }
    def self.credit_left(now)
      unused(CreditBatch.where(payer_id: Identity::Access.closed.select(:id)), now).group_by(&:payer)
    end

    # The ids of those of these logins that HiCoach still has money to give back to: a refund that hasn't gone through
    # and that staff haven't settled by hand, or money their card paid for nothing (LeftOverPayment).
    def self.to_be_paid(users)
      refunds = CardRefund.unfinished
      left_over = CardPayment.where(id: LeftOverPayment.open.select(:card_payment_id))
      [ CardPayment.where(id: refunds.select(:card_payment_id)).or(left_over), ClassMonth.where(id: refunds.select(:class_month_id)),
        PackagePurchase.where(id: refunds.select(:package_purchase_id)) ].flat_map { _1.where(payer_id: users.select(:id)).distinct.pluck(:payer_id) }.uniq
    end

    # The batches with credit that can still be booked with.
    def self.unused(batches, now)
      batches.bookable(Credits.today(now)).where("minutes > paid_back_minutes")
             .includes(:credit_uses, payer: :coach_profile, coach_profile: :user).select { _1.left_minutes.positive? }
    end

    # "3 h of credit with Daniel Reyes and 1 h of credit with Mei Tan", at most three coaches by name.
    def self.with_coaches(batches)
      coaches = batches.group_by { _1.coach_profile.user.name }.sort.map { |name, theirs| "#{Copy.credits(theirs.sum(&:left_minutes))} with #{name}" }
      (coaches.first(3) + (coaches.size > 3 ? [ "credit with #{coaches.size - 3} more" ] : [])).to_sentence
    end

    # The package links made for these logins that nobody has bought through or cancelled.
    def self.links(user_ids)
      open = PackageLink.where(cancelled_at: nil).where.not(id: PackagePurchase.linked)
      open.where(payer_id: user_ids).or(open.where(claimed_by_id: user_ids))
    end

    def initialize(user, now: Time.current, ends_credit: false)
      @user = user
      @now = now.in_time_zone
      @ends_credit = ends_credit
    end

    # What becomes of the person's unused credit, a line for each coach and sport. Credit with a coach whose account is
    # off can't be booked, and who gets its money isn't decided: it stays on record for staff to settle
    # (credit_left) until its last day. Then it runs out like any other, and pays that coach.
    def credit_lines
      for_staff = credit_batches.select { coach_off?(_1) && !stops?(_1) }
      by_coach(ending).map { |credit| "You lose #{credit}. Nothing is paid back." } +
        by_coach(for_staff).map { |credit| "You have #{credit}, who can't be booked now. HiCoach's staff look at it and write to you at #{@user.email}." }
    end

    # "3 h of credit", what closing ends with every coach together. Nil with none.
    def lost
      minutes = ending.sum(&:left_minutes)
      Copy.credits(minutes) if minutes.positive?
    end

    # What closing does to a student's or parent's things, for the screen.
    def does
      card = @user.payment_cards.active.first
      [ "You can no longer book lessons or buy packages, and coaches can no longer send you any.",
        "Your coaches can still read their chats with you. Nobody can send new messages.",
        "Reviews you wrote stay, without your name.",
        "Requests still waiting for an answer, links sent to you and waiting-list places are cancelled. Nothing is charged.",
        ("A package payment you haven't finished is given up. Nothing is taken from your card." if PackagePurchase.exists?(payer_id: @user.id, status: "starting")),
        ("Your packages stop renewing by themselves." if PackagePurchase.paid.exists?(payer_id: @user.id, auto_renew: true)),
        ("Your saved card, #{card.label}, is removed. The records of your payments stay." if card),
        ("Your children's names stay with the records of their lessons. A child with another parent linked stays on " \
         "that parent's account. Nobody can open the profile of a child without one, and that child's birth year is deleted." if Children.of(@user).any?) ].compact
    end

    # Nothing of a student's own is on the retention policy's "at once" list beyond what every login has.
    def deleted = []
    def kept = nil

    # What closing does to a student's records, inside the closing's lock: the package links made for
    # them are cancelled, so no coach is left with a link nobody can buy through. Requests still
    # waiting, lesson links, waiting-list places and packages that renew are SwitchedOff::Close's,
    # once the closing is saved. The credit given up ends as well, and pays its coach what run-out credit pays (Packages::Earn).
    def settle
      end_credit if @ends_credit
      self.class.links(@user.id).update_all(cancelled_at: @now, updated_at: @now)
    end

    # What closing ends outside the database, at Airwallex. A package payment they hadn't finished is
    # given up (Packages::Buy.drop_unfinished: a hold is let go, and a promo code's use comes back);
    # if Airwallex can't be asked, Packages::Buy.sweep settles it within the hour or gives it up after
    # its 2 days. Then HiCoach's permission to charge the saved card: the card's row stays as the
    # record its payments point at, and stays active until Airwallex has answered, so a failure is
    # tried again by the hourly sweep. No card of a closed account is held or charged meanwhile
    # (Identity::Access.check_payer!). A card they had replaced goes the same way: its permission ended
    # when they saved the next one, unless Airwallex couldn't be reached then (Payments::SaveCard).
    def delete_outside
      Identity::CloseAccount.attempt(@user, package: "unfinished payment") { Packages::Buy.drop_unfinished(@user, now: @now) }
      @user.payment_cards.permitted.each do |card|
        Identity::CloseAccount.attempt(@user, card: card.id) do
          gateway = Payments.gateway or raise Payments::Unavailable, "payments are off"
          gateway.disable_consent(card.consent_id)
          card.update_columns(status: "disabled", replaced_at: card.replaced_at || @now, updated_at: @now)
        end
      end
      # And any Airwallex has that HiCoach never heard of.
      Identity::CloseAccount.attempt(@user, card: "permissions HiCoach doesn't know") { Payments::LostPermissions.new(@user, now: @now).end_all }
    end

    # --- What is outstanding ---------------------------------------------------------------------
    #
    # Each mirrors the coach's (Coach::CloseAccount), seen from the side that pays. Requests still
    # waiting for an answer, links and waiting-list places are not here: closing closes them free.
    def outstanding
      [ credit, *kept_credit, lessons, weekly, classes, late_places, settling, reports, deciding, owed, disputes, pending ].compact
    end

    private

    def theirs(records) = records.where(payer_id: @user.id).or(records.where(learner_id: own_learners))
    def own_learners = @own_learners ||= Learner.where(user_id: @user.id).ids

    # Credit of every kind: bought in a package, or given back by a coach or by HiCoach with no price.
    def credit
      batches = credit_batches
      batches = batches.select { stops?(_1) } if @ends_credit
      return if batches.empty?

      Item.new("my_credit", "You still have #{self.class.with_coaches(batches)}.",
               "Use it first, or write to #{Emails::HELP}. Closing gives nothing up and pays nothing back.", "/my/home")
    end

    def credit_batches = @credit_batches ||= self.class.unused(CreditBatch.where(payer_id: @user.id), @now)
    def ending = credit_batches.reject { coach_off?(_1) }
    def coach_off?(batch) = Identity::Access.refused?(batch.coach_profile.user)

    # Staff couldn't write to them about it: there is no address, or Apple may stop passing on email to theirs once closing
    # has ended the Apple sign-in.
    def stops?(batch) = coach_off?(batch) && (@user.email.blank? || @user.email.end_with?(Identity::SignInCode::APPLE_RELAY))

    # "3 h of tennis credit with Daniel Reyes"
    def by_coach(batches)
      batches.group_by { [ _1.coach_profile.user.name, _1.sport.name.downcase ] }.sort_by(&:first).map do |(coach, sport), theirs|
        "#{Copy.duration(theirs.sum(&:left_minutes))} of #{sport} credit with #{coach}"
      end
    end

    # The batches the person read about, inside the closing's locks. They are read again under their own lock: staff extend
    # credit without the coach's.
    def end_credit
      CreditBatch.where(id: ending.map(&:id)).order(:id).lock.each do |batch|
        batch.update!(given_up_from: batch.expires_on, expires_on: Credits.today(@now) - 1)
        Packages::Earn.expire(batch, now: @now) if batch.package_purchase&.then { _1.paid? && !_1.settled? }
      end
    end

    # Credit kept for a request the coach hasn't answered, one item for each request: closing cancels the request, and
    # the credit would come back to an account nobody can book with. Credit of a package whose payment the bank has
    # taken back goes to nobody once the request is taken back (Packages::Chargeback.follow), so nothing is left to use.
    def kept_credit
      asked = Lesson.where(payer_id: @user.id, status: "waiting_for_coach").order(:starts_at, :id).includes(coach_profile: :user)
      asked.filter_map do |lesson|
        uses = CreditUse.where(status: "reserved", lesson_id: lesson.id).includes(credit_batch: { package_purchase: :card_disputes })
                        .select { _1.credit_batch.expires_on >= Credits.today(@now) }
        next if uses.empty?

        gone, back = uses.partition { Credits.taken_by_bank?(_1) }
        coach = lesson.coach_profile.user.name
        kept = "is kept for the lesson you asked #{coach} for on #{Copy.day_time(lesson.starts_at)}."
        Item.new("my_kept_credit",
                 [ ("#{Copy.credits(back.sum(&:minutes))} #{kept}" if back.any?),
                   ("#{Copy.credits(gone.sum(&:minutes))} #{kept} It doesn't come back to you, because your bank took back what you paid for it." if gone.any?) ].compact.join(" "),
                 if back.any? && @ends_credit then "Take the request back first. If you close after that, you lose the credit and nothing is paid back."
                 elsif back.any? then "Take the request back, then use the credit or write to #{Emails::HELP}. Closing gives nothing up and pays nothing back."
                 else "Take the request back. This credit then no longer stops you from closing."
                 end, "/my/lessons/#{lesson.id}")
      end
    end

    def lessons
      count = theirs(Lesson).where(status: "confirmed").where("ends_at > ?", @now).count
      Item.new("my_lessons", "#{some(count, 'lesson')} you booked #{count == 1 ? 'is' : 'are'} still to come.", "Lessons. Take or cancel each one first.", LESSONS) if count.positive?
    end

    def weekly
      count = theirs(RecurringSeries).where(status: "active").count
      return unless count.positive?

      Item.new("my_weekly", "#{some(count, 'weekly lesson')} you booked #{count == 1 ? 'is' : 'are'} still running.", "Lessons. End each weekly lesson first.", LESSONS)
    end

    # A place in a class still to come, a weekly class they are in, a month of one not paid yet, and a
    # class their own booking started, which goes with the student who started it.
    def classes
      to_come = GroupClass.where(status: "open").where("ends_at > ?", @now)
      return unless theirs(GroupClassPlace).where(status: SwitchedOff::Booked::OPEN_PLACES, group_class_id: to_come.select(:id)).exists? ||
                    theirs(GroupClassMember).confirmed.exists? || theirs(ClassMonth).open.exists? ||
                    to_come.exists?(started_by_id: own_learners) || GroupClassSeries.exists?(status: "active", started_by_id: own_learners)

      Item.new("my_classes", "You have a place in a group class still to come, or in a weekly class.", "Lessons. Give up each place first.", LESSONS)
    end

    # A place given up late in a class still to come: it is charged when the class ends, from an account
    # that is open.
    def late_places
      return unless Payments.on?

      ends_at = GroupClass.where(status: "open", id: late_in_classes).where("ends_at > ?", @now).maximum(:ends_at) or return
      Item.new("my_late_places", "You gave up a place in a group class late, so it is charged when the class ends.",
               "Nothing to do. You can close your account after the class on #{Copy.day_time(ends_at)} has been charged.")
    end

    def late_in_classes = theirs(GroupClassPlace).late.where(monthly: false).select(:group_class_id)

    # Ended, or cancelled late, and not charged yet (CardChargesJob, ClassPaymentsJob). Where payments
    # are off nothing is ever charged, so nothing waits.
    def settling
      return unless Payments.on?

      return unless theirs(Lesson).where(status: "confirmed", ends_at: ..@now).exists? ||
                    Payments::Charge.still_to_charge(payer_id: @user.id, now: @now).any? ||
                    ended_classes.where(settled_at: nil).exists? || theirs(GroupClassPlace).to_charge_after_all.exists? ||
                    GroupClass.exists?(status: "cancelled", cancelled_reason: "starter", settled_at: nil, id: late_in_classes)

      Item.new("my_settling", "A lesson or class you booked that ended, or was cancelled late, is still being charged.",
               "Nothing to do. This takes a few minutes, or longer while a report about it waits. Then try again.")
    end

    # The classes that have ended in which they had a place they pay for.
    def ended_classes
      GroupClass.where(status: "open", ends_at: ..@now, id: theirs(GroupClassPlace).paid_for.select(:group_class_id))
    end

    # A weather report or a report that the coach didn't show up, still waiting for the coach's answer.
    def reports
      lessons = theirs(Lesson).select(:id)
      if StudentWeatherReport.answerable.exists?(lesson_id: lessons) || NoShowReport.answerable.exists?(lesson_id: lessons) then what = "lesson"
      elsif [ StudentWeatherReport, NoShowReport ].any? { |report| report.answerable.exists?(group_class_place_id: theirs(GroupClassPlace).select(:id)) } then what = "class"
      else return
      end

      Item.new("my_reports", "A report you sent about a #{what} is waiting for the coach's answer.", "You can close once it has been answered.")
    end

    def deciding
      open = Disagreement.undecided
      counts = { "lesson" => open.where(lesson_id: theirs(Lesson).select(:id)).count,
                 "class place" => open.where(group_class_place_id: theirs(GroupClassPlace).select(:id)).count }.select { _2.positive? }
      return if counts.empty?

      Item.new("my_deciding", "HiCoach is still deciding about #{counts.map { |what, count| some(count, what) }.to_sentence} you booked.",
               "You can close once HiCoach has decided.")
    end

    # An unpaid lesson or class place, and credit used from a package whose payment the bank took back.
    def owed
      cents = UnpaidCharge.owing.where(payer_id: @user.id).sum(:amount_cents)
      Item.new("my_owed", "You still owe #{Copy.money(cents)}.", "Account, Your card. It says what the money is for and how to pay it.", "/my/account/card") if cents.positive?
    end

    # A payment they disputed with their bank, until the bank has decided. If the bank takes the money
    # they can come to owe for what they used, and if it doesn't, credit can come back to them: both
    # need an account that is open.
    def disputes
      open = CardDispute.still_open
      return unless open.where(card_payment_id: CardPayment.where(payer_id: @user.id).select(:id))
                        .or(open.where(package_purchase_id: PackagePurchase.where(payer_id: @user.id).select(:id)))
                        .or(open.where(class_month_id: ClassMonth.where(payer_id: @user.id).select(:id))).exists?

      Item.new("my_disputes", "Your bank is still looking at a payment you disputed.", "You can close once the bank has decided.")
    end

    # The 48 hours they have to tell HiCoach about a problem with a lesson are over before they
    # leave: afterwards they couldn't sign in to do it, or to answer the coach.
    def pending
      free_at = contest_over_at or return

      Item.new("my_pending", "A lesson or class you booked ended less than #{HOURS} hours ago.",
               "You have #{HOURS} hours after a lesson to report a problem with it. You can close your account after #{Copy.day_time(free_at)}.")
    end

    # When the last contest window still open closes (Disagreements.until), or nil when none is open:
    # a lesson or class that ended less than 48 hours ago, and a cancelled lesson that they or the coach
    # can still disagree with, whose 48 hours run from the time it was booked for. The coach's counts
    # because HiCoach can then charge the lesson after all.
    def contest_over_at
      since = @now - HOURS.hours
      lessons = theirs(Lesson).where("ends_at > ?", since)
      ended = lessons.where(status: %w[confirmed completed], ends_at: ..@now).maximum(:ends_at)
      cancelled = lessons.where(status: "cancelled").includes(:cancellation, :disagreement)
                         .select { |lesson| %w[student coach].any? { Disagreements.open?(lesson, side: _1, now: @now) } }.map(&:ends_at).max
      classes = ended_classes.where("ends_at > ?", since).maximum(:ends_at)
      [ ended, cancelled, classes ].compact.max&.+(HOURS.hours)
    end

    def some(count, word) = "#{count} #{word.pluralize(count)}"
  end
end
