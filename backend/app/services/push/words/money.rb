module Push
  class Words
    # Money: a coach's price change (the price email's words, Emails::PriceChange), a payment the bank took
    # back, a payout, a distance charge that changed with the place, packages and credit.
    module Money
      private

      def price_rise = price_change
      def price_drop = price_change
      def price_rise_cancelled = price_change
      def rate_rise_for_new_bookings = price_change
      def price_rise_kept = price_change

      # The email's subject and lines for this one notice. A drop alone isn't emailed, so the email has no
      # subject for it.
      def price_change
        coach, sport = price_coach_and_sport
        return unless coach && sport

        message = Emails::PriceChange.new(coach, sport, [ @notification ]).message
        title = if @kind == "price_drop" && @data["cancelled_rate_cents"].nil?
          "#{Copy.first_name(coach.user.name)}'s price for #{sport.name.downcase} is going down"
        else message.subject
        end
        [ title, message.lines.join(" ").squish, "/my/lessons" ]
      end

      # A weekly lesson's coach and sport; a rise for new bookings names its sport and the lessons that keep their price.
      def price_coach_and_sport
        return [ series.coach_profile, series.sport ] if series

        lesson = Lesson.find_by(id: Array(@data["lessons"]).first&.fetch("lesson_id", nil))
        [ lesson&.coach_profile, Sport.find_by(id: @data["sport_id"]) ]
      end

      # The lesson's payment note for the coach (Coach::LessonDetailLines.payment_note).
      def lesson_charge_disputed
        note = if @data["refunded"] then :dispute_refunded
        else @data["over"] ? :dispute_lost : :dispute_taken
        end
        dispute(note, "disputed")
      end

      # covered: the bank still has the money, but HiCoach had some of it left (Payments::Chargeback).
      def lesson_dispute_returned = @data["covered"] ? dispute(:dispute_covered, "back in your wallet") : dispute(:dispute_returned, "back")

      # What the bank took came off withdrawals not yet sent (Payments::Chargeback.recover).
      def withdrawals_smaller
        Array(@data["withdrawals"]).map do |withdrawal|
          was, cents = withdrawal.values_at("was_cents", "cents")
          "Your withdrawal of #{Copy.money(was)} #{cents.positive? ? "is now #{Copy.money(cents)}" : "isn't paid: all of it goes to this"}."
        end.join(" ").presence
      end

      # A dispute the coach read of while it was open, over and not won: what it took stays off.
      def lesson_dispute_lost
        [ "Payment for #{Copy.day(at('starts_at'))} isn't coming back",
          "#{not_won(@lesson&.payer&.name || @data.fetch('student_name'), 'payment')} the #{Copy.money(@data.fetch('amount_cents'))} already off your " \
          "wallet stays off. It isn't taken again.", @lesson ? "/lessons/#{@lesson.id}" : "/wallet" ]
      end

      # Staff marked what the student owed as paid outside the app (Payments::Unpaid.mark_paid).
      def owed_marked_paid
        money = Copy.money(@data.fetch("amount_cents"))
        coach = Copy.first_name(@data.fetch("coach_name"))
        what = if @data["starts_at"] then "#{named(@data.fetch('learner_name'))} #{@data.fetch('noun')} on #{Copy.day_time(at('starts_at'))}"
        else "the credit you used with #{coach}"
        end
        owed = UnpaidCharge.owing.where(payer: user).sum(:amount_cents)
        address = if owed.positive? then WebAddress.url("account/card")
        elsif @lesson then lesson_screen
        else group_class ? class_screen : "/my/packages"
        end
        [ "#{money} is marked as paid", "HiCoach marked the #{money} for #{what} as paid to #{@data.fetch('paid_to') == 'coach' ? coach : 'HiCoach'}. " \
                                        "#{owed.positive? ? "You still have #{Copy.money(owed)} to pay before you can book again." : 'You can book again.'}", address ]
      end

      def not_won(payer, what) = "The dispute of #{Copy.first_name(payer)}'s #{what} wasn't won, so"

      def dispute(note, said)
        payer_name = @lesson&.payer&.name || @data.fetch("student_name")
        [ "Payment for #{Copy.day(at('starts_at'))} #{said}",
          [ Coach::LessonDetailLines.payment_note(note, payer: Copy.first_name(payer_name), cents: @data.fetch("amount_cents")), withdrawals_smaller ].compact.join(" "),
          @lesson ? "/lessons/#{@lesson.id}" : "/wallet" ]
      end

      # The coach's side of lesson_unpaid and class_unpaid: their pay waits for the money (Payments::Unpaid).
      def lesson_not_paid_yet
        payer = Copy.first_name(@data.fetch("payer_name")).upcase_first
        what = @data["no_card"] ? "#{payer} had no card to charge for #{owed_for}." : "#{payer}'s payment for #{owed_for} didn't go through."
        [ "Not paid for yet", "#{what} #{payer} can't book again until it's paid, and you're paid once the money arrives.",
          owed_for_screen ]
      end

      # What lesson_not_paid_yet told of is paid, or HiCoach pays the coach without waiting for it ("covered"), or makes up
      # what went back by mistake ("made_up": Disagreements::MakeUp).
      def lesson_paid_later
        if @data["made_up"]
          return [ "HiCoach has paid you", "Too much was given back for #{owed_for}. HiCoach has paid you #{Copy.money(@data.fetch('amount_cents'))} for it.", owed_for_screen ]
        end

        payer = Copy.first_name(@data.fetch("payer_name")).upcase_first
        return [ "HiCoach has paid you", "#{payer} hasn't paid for #{owed_for} yet. HiCoach has paid you for it.", owed_for_screen ] if @data["covered"]

        [ "Paid for now", "#{payer} has paid for #{owed_for}, so you're paid for it too.", owed_for_screen ]
      end

      # "Chloe's lesson on Sat 19 Dec, 9:00 am", "the lesson on ..." for the payer's own, "Chloe's place in Beginners' clinic on ...".
      def owed_for
        whose = @data["learner_name"] == @data["payer_name"] ? "the" : "#{Copy.first_name(@data.fetch('learner_name'))}'s"
        what = @lesson ? "#{whose} lesson" : "#{whose} place in #{@data.fetch('title')}"
        "#{what} on #{Copy.day_time(at('starts_at'))}"
      end

      def owed_for_screen = @lesson ? "/lessons/#{@lesson.id}" : "/wallet"

      # The wallet's words for a withdrawal: "Couldn't be paid: check your bank account, and HiCoach will send it again".
      def payout_paid
        paid = "#{Copy.money(@data.fetch('amount_cents'))} was paid to your #{@data.fetch('bank_account')}"
        # The same withdrawal arrived twice (Payouts::Outcome).
        return [ "Withdrawal paid twice", "#{paid} a second time. It is off your wallet, and your next earnings make it up.", "/wallet" ] if @data["again"]

        [ "Withdrawal paid", "#{paid}.", "/wallet" ]
      end

      # The first payout to it waits until that Sunday (CoachBankAccount.pays_from), and the coach's very first one for the ID too.
      def bank_account_changed
        account = @data.fetch("bank_account")
        sunday = Copy.day(Date.iso8601(@data.fetch("pays_from")))
        paid = if @data["id_waits"]
          "Your first payout waits until HiCoach has checked your ID. It can't go to your #{account} before #{sunday}."
        else
          "The first withdrawal to your #{account} can be paid on #{sunday}."
        end
        [ "Your bank account was changed", "#{paid} Wasn't you? Write to #{Emails::HELP}.", "/wallet" ]
      end

      def payout_failed
        cents = @data.fetch("amount_cents")
        less = @data["less_cents"].to_i
        what = if less < cents
          ": check your bank account, and HiCoach will send it again#{", less #{Copy.money(less)} for #{@data.fetch('less_for', 'a payment a student gets back')}" if less.positive?}."
        else ". It isn't sent again, because it covers #{@data.fetch('covers', 'a payment a student gets back')}."
        end
        [ "Withdrawal not paid", "#{Copy.money(cents)} to your #{@data.fetch('bank_account')} couldn't be paid#{what}", "/wallet" ]
      end

      # Staff asked for new pictures of the coach's ID (Admin::Verification#refuse_id!). Why is on the page, not on a locked phone.
      def id_picture_needed
        [ "New picture needed", "Please send a new picture of your ID.#{' Your first payout waits for it.' if @data['payout_waits']}", "/settings/id-check" ]
      end

      # Staff hold a withdrawal back, or let it go (Payouts::Hold). Why is staff's own note.
      def payout_held
        [ "Withdrawal on hold", "Your withdrawal of #{Copy.money(@data.fetch('amount_cents'))} is on hold while HiCoach checks it. " \
                                "You don't need to do anything. We tell you when it goes on.", "/wallet" ]
      end

      def payout_released
        [ "Withdrawal goes on", "Your withdrawal of #{Copy.money(@data.fetch('amount_cents'))} is no longer on hold. #{@data.fetch('standing')}.", "/wallet" ]
      end

      # HiCoach's fee changes, or a change is off: the email's words (Fees::Told), told to every coach.
      def fee_change = [ Fees::Told.title(@kind, @data), Fees::Told.lines(@kind, @data).join(" "), "/wallet" ]
      def fee_change_cancelled = fee_change

      # The coach moved a lesson to a new place, so its distance charge was worked out again. Staff's own notice says it when
      # they did (lesson_changed_by_hicoach).
      def distance_charge_changed
        return unless @lesson

        old_cents, new_cents, count = @data.values_at("old_cents", "new_cents", "lessons").map(&:to_i)
        to = " to #{changed_place}" if changed_place
        charge = new_cents.zero? ? "there is no distance charge now" : "the distance charge is now #{Copy.money(new_cents)} a lesson"
        was = " It was #{Copy.money(old_cents)}." if old_cents.positive?
        [ "Distance charge changed", "#{Copy.first_name(@data.fetch('coach_name'))} changed the place of #{whose} lesson on " \
                                     "#{Copy.day_time(at('starts_at'))}#{later_lessons(count)}#{to}, so #{charge}.#{was}", "/my/lessons/#{@lesson.id}" ]
      end

      # The coach lowered the price of one booked lesson: "Daniel lowered the price of your lesson on Sat 12 Dec, 10:00 am
      # from S$80 to S$60. S$60 is charged to your card when it ends."
      def lesson_price_lowered
        return unless @lesson

        extra = @data["surcharge_cents"].to_i
        with = "With the #{Copy.money(extra)} distance charge, " if extra.positive?
        [ "Lesson on #{Copy.day(at('starts_at'))} costs less", "#{Copy.first_name(@data.fetch('coach_name'))} lowered the price of #{whose} lesson on #{Copy.day_time(at('starts_at'))} " \
                                    "from #{Copy.money(@data.fetch('old_cents'))} to #{Copy.money(@data.fetch('new_cents'))}. " \
                                    "#{with}#{Copy.money(@data.fetch('card_cents'))} is charged to your card when it ends.", "/my/lessons/#{@lesson.id}" ]
      end

      # With the coach's own promo code: "Lisa bought 10 hours of tennis for S$915. Lisa used your code SUMMER10: S$40 off."
      def package_bought
        used = Copy.promo_used(@data.fetch("payer_name"), @data["promo_code"], @data["promo_off_cents"].to_i) if @data["promo_code"]
        [ "Package bought",
          [ "#{Copy.first_name(@data.fetch('payer_name'))} bought #{package_title} for #{Copy.money(@data.fetch('price_cents'))}.", used ].compact.join(" "),
          # Paid per lesson, it adds nothing to the wallet yet: the list says who has the credit.
          @data["payout"] == "per_lesson" ? "/students" : "/wallet" ]
      end

      # Home's "Your 10 hours of tennis renews automatically.", an hour before it does; or what stops it, as Home says it.
      # While staff have renewals off (RenewalSwitch), what credit is left and where to buy it again.
      def package_renews_soon
        return package_runs_out if @data["reason"] == ::Packages::Renew::OFF

        stops = case @data["reason"]
        when "price_changed" then "#{package_coach} has changed it since you bought it, so you are asked before anything is bought."
        when "shorter_credit" then "Bought again, its credit would last #{@data.fetch('weeks')} weeks, not #{@data.fetch('weeks_before')}, so you are asked before anything is bought."
        when "no_card" then "It needs a saved card to renew."
        end
        return [ "Your package is nearly used up", "Your #{package_title} with #{package_coach} is down to its last hour. #{stops}", "/my/packages" ] if stops

        [ "Your package renews soon", "Your #{package_title} with #{package_coach} renews automatically for " \
                                      "#{Copy.money(@data.fetch('price_cents'))} when its last hour is booked.", "/my/packages" ]
      end

      def package_runs_out
        left = @data.fetch("minutes_left")
        what = "#{package_title} with #{package_coach}"
        said = left.positive? ? "You have #{Copy.duration(left)} of credit left to book from your #{what}." : "All the credit of your #{what} is booked or used."
        return [ "Your package is nearly used up", "#{said} It doesn't renew automatically.", "/my/packages" ] unless @data["coach_slug"]

        [ "Your package is nearly used up", "#{said} It doesn't renew automatically. #{owed_first || "You can buy it again in #{package_coach}'s packages."}",
          owed_first ? WebAddress.url(Student::CardPage::WEB_PATH) : "/my/coaches/#{@data['coach_slug']}/packages" ]
      end

      def package_renewed
        cents = @data["price_cents"].to_i
        paid = Array(@data["paid_lessons"]).size
        [ "Package renewed",
          [ "Your #{package_title} with #{package_coach} renewed#{cents.positive? ? ": #{Copy.money(cents)} was charged to your card" : ''}.",
            ("It paid for #{paid} #{paid == 1 ? 'lesson' : 'lessons'} you owed." if paid.positive?),
            package_left, ("The new credit lasts until #{Copy.day_year(lasts_until)}." if lasts_until) ].compact.join(" "),
          "/my/packages" ]
      end

      # Bought through a link: a renewal's words, for a first purchase.
      def package_bought_by_you
        cents = @data["price_cents"].to_i
        paid = @data["paynow"] ? "you paid #{Copy.money(cents)} by PayNow" : "#{Copy.money(cents)} was charged to your card" if cents.positive?
        [ "Package bought",
          [ "You bought #{package_title} with #{package_coach}#{": #{paid}" if paid}.", package_left,
            ("The credit lasts until #{Copy.day_year(lasts_until)}." if lasts_until) ].compact.join(" "), "/my/packages" ]
      end

      def package_left
        "#{Copy.credits(@data['minutes_left']).upcase_first} is left to book with #{package_coach}." if @data["minutes_left"]
      end

      # The coach can have changed how long it lasts since the last time, so the new credit's last day is said.
      def lasts_until = @lasts_until ||= PackagePurchase.find_by(id: @data["purchase_id"])&.credit_batch&.expires_on

      # As the urgent email for a declined renewal says it ("Your package with Daniel didn't renew"), with why.
      # The package's link screen is where it is bought again (at a new price, or with a card added on hicoach.app).
      # A package that is gone, or an account switched off, has no link to buy through: Home.
      def package_renewal_stopped
        coach = package_coach
        why, address =
          case @data.fetch("reason")
          when "price_changed" then [ "#{coach} has changed it. #{owed_first || 'You can buy it again at the new price.'}", buy_again_address ]
          when "shorter_credit" then [ "Bought again, its credit lasts #{@data.fetch('weeks')} weeks, not #{@data.fetch('weeks_before')}. #{owed_first || 'You can buy it again.'}", buy_again_address ]
          when "account_stopped" then [ Copy.refusal("account_stopped"), nil ]
          when "no_card" then [ "You have no saved card. #{owed_first || 'Add a card, then buy it again.'}", buy_again_address ]
          when "not_finished" then [ "The payment didn't go through, and nothing was charged.#{" #{owed_first || 'You can buy it again.'}" if @data['link_url']}", buy_again_address ]
          else [ "#{coach} doesn't offer it now.", nil ]
          end
        [ "Your package with #{coach} didn't renew", "Your #{package_title} with #{coach} didn't renew. #{why}", address || "/my/home" ]
      end

      # Its coach's account was switched off (SwitchedOff), which isn't said.
      def package_renewal_off
        [ "Your package with #{package_coach} won't renew", "HiCoach turned off automatic renewal for your #{package_title} with #{package_coach}. " \
                                                            "Nothing is charged for it when the last hour is booked.", "/my/packages" ]
      end

      # The price was held for a package bought by hand, and let go as Airwallex wouldn't take it (Packages::Buy.sweep).
      def package_not_bought
        [ "Your package with #{package_coach} wasn't bought",
          "The payment for your #{package_title} with #{package_coach} didn't go through, and nothing was charged." \
          "#{" #{owed_first || 'You can buy it again.'}" if @data['link_url']}", buy_again_address || "/my/home" ]
      end

      # A payment that became no purchase (Packages::Buy.send_back).
      def package_money_back
        cents = Copy.money(@data.fetch("amount_cents"))
        [ "Your #{cents} is going back", "The #{cents} you paid#{' by PayNow' if @data['paynow']} for #{package_title} with #{package_coach} gave you no credit. " \
                                         "All of it is going back to the #{paid_back_to}. It can take a few days to show.", "/my/packages" ]
      end

      # Airwallex can't say after a day what became of a payment for a package that renews; or it could, and the
      # payment they made by hand went through (Packages::Renew.tell_paid).
      def package_renewal_waiting
        coach = package_coach
        if @data.fetch("reason") == "paid"
          return [ "Your package with #{coach} is paid", "Your payment of #{Copy.money(@data.fetch('price_cents'))} for #{package_title} with #{coach} " \
                                                         "went through, and you have the credit.", "/my/packages" ]
        end

        [ "Your package with #{coach} hasn't renewed yet", "A payment for your #{package_title} with #{coach} is still being checked with the bank. " \
                                                           "Until we know what became of it, nothing more is taken for this package. We tell you then.", "/my/packages" ]
      end

      # Staff moved the last day of a batch of credit (Admin::ExtendCredit).
      def credit_extended
        [ "Credit extended", "Your #{Copy.duration(@data.fetch('minutes_left'))} of #{@data.fetch('sport_name').downcase} credit with " \
                             "#{package_coach} now expires on #{Copy.day_year(on('expires_on'))}. It was " \
                             "#{Copy.day_year(on('previous_expires_on'))}.", "/my/packages" ]
      end

      # 14 days before credit's last day (Credits::EndsSoon). Only what isn't booked, and "book" only when they can.
      def credit_ends_soon
        coach = package_coach
        day = Copy.day(on("expires_on"))
        ends = { 0 => "today, #{day}", 1 => "tomorrow, #{day}" }.fetch((on("expires_on") - on("today")).to_i, "on #{day}")
        fact = "#{Copy.duration(@data.fetch('minutes_left'))} of your #{"#{@data['sport_name'].downcase} " if @data['sport_name']}credit with #{coach} " \
               "isn't booked yet and expires #{ends}."
        rest = case @data["why_not"]
        when nil then "Book by then to use it. The lesson itself can be later."
        when "coach_off" then "#{coach} isn't taking bookings on HiCoach right now."
        when "owed" then Copy.refusal("book_payment_owed")
        when "no_times" then "#{coach} has no free times to book right now. Message #{coach} to set up a lesson."
        end
        [ "Your credit expires soon", [ fact, rest ].compact.join(" "),
          @data["why_not"] ? "/my/packages" : "/my/coaches/#{@data.fetch('coach_slug')}/book" ]
      end

      # HiCoach removed the coach: what the unused credit was worth goes back to the card (Packages::PayBack), or waits for
      # the payer's bank or for HiCoach ("stands"). "again": where that money is now, once it changed.
      def package_paid_back
        coach = package_coach
        credit = "#{Copy.duration(@data.fetch('minutes'))} of #{@data.fetch('sport_name').downcase} credit with #{coach}"
        sum = Copy.money(@data.fetch("amount_cents"))
        return [ "Money for your credit with #{coach}", paid_back_now("#{sum} for your #{credit}"), "/my/packages" ] if @data["again"]

        worth = ": what that credit was worth, without HiCoach's fee."
        back = if @data.fetch("amount_cents").positive?
          @data["stands"] ? "#{sum} is due to you#{worth} #{paid_back_waits}" : "#{sum} is going back to the #{paid_back_to}#{worth} It can take a few days to show."
        end
        [ "#{coach} is no longer on HiCoach", [ "#{coach} is no longer on HiCoach, so your #{credit} can't be used.", back,
                                                 ("#{@data['promo_code']} doesn't count as used any more." if @data["promo_code"]) ].compact.join(" "),
          "/my/packages" ]
      end

      def paid_back_now(money)
        case @data.fetch("stands")
        when "going_back" then "#{money} is going back to the #{paid_back_to}. It can take a few days to show."
        when "bank_paid" then "Your bank gave you back the #{Copy.money(@data.fetch('bank_cents'))} you paid, so the #{money} isn't sent as well."
        when "settled" then "#{money} was settled another way. If you don't know how, message HiCoach on WhatsApp at #{WhatsappNumber.hicoach}."
        else "#{money} is due to you. #{paid_back_waits}"
        end
      end

      def paid_back_waits
        return "It can't go back to your card while your bank looks at your dispute of this payment. We tell you when that changes." if @data["stands"] == "bank_open"

        if @data["stands"] == "too_late"
          return "You paid by PayNow more than 90 days ago, so it may not be able to go back to that bank account. HiCoach is finding out how to send it to you. We tell you then."
        end

        part = @data["bank_cents"].to_i
        "Your bank #{part.positive? ? "gave you #{Copy.money(part)} of this payment back" : 'asked about this payment'}, so HiCoach first checks what is " \
          "still due to you. We tell you then."
      end

      def paid_back_to = @data["paynow"] ? "bank account you paid from" : "card you paid with"

      # The money package_paid_back said is going back, or a payment that became no purchase (Packages::Buy.send_back).
      def package_not_sent(refund)
        bought = refund.package_purchase
        [ "#{package_refund(bought, refund.amount_cents)} couldn't be sent back to the #{package_paid_from(bought)}.", "/my/packages" ]
      end

      def package_refund(bought, cents)
        what = "#{bought.title} with #{Copy.first_name(bought.coach_profile.user.name)}"
        bought.paid? ? "#{Copy.money(cents)} for what wasn't used of your #{what}" : "The #{Copy.money(cents)} you paid for #{what}, which gave you no credit,"
      end

      def package_paid_from(bought) = bought.paynow? ? "bank account you paid from" : "card you paid with"

      # The student's bank took a package's payment back, or gave it back (Packages::Chargeback). The coach is
      # told what happened to the credit that wasn't used: off the wallet when the package was paid upfront
      # (amount_cents), else never paid.
      def package_charge_disputed
        credit = Copy.duration(@data.fetch("minutes"))
        cents = @data.fetch("amount_cents")
        # Nothing comes back once the bank has decided, or HiCoach accepted it, before the coach was told.
        over = @data["over"]
        what = if cents.positive? then "#{Copy.money(cents)} is off your wallet for the #{credit} not used#{', and goes back if the dispute is won' unless over}."
        else "The #{credit} not used can't be booked, and pays you nothing#{' unless the dispute is won' unless over}."
        end
        [ "#{package_payment} disputed", [ "#{package_disputed} and the bank took it back. #{what}", withdrawals_smaller ].compact.join(" "), "/wallet" ]
      end

      def package_dispute_returned
        credit = "the #{Copy.duration(@data.fetch('minutes'))} of credit can be booked again"
        cents = @data.fetch("amount_cents")
        what = cents.positive? ? "#{Copy.money(cents)} is back in your wallet, and #{credit}." : "#{credit.upcase_first}."
        [ "#{package_payment} back", "#{package_disputed} and the bank gave it back. #{what}", "/wallet" ]
      end

      def package_dispute_lost
        credit = Copy.duration(@data.fetch("minutes"))
        cents = @data.fetch("amount_cents")
        what = if cents.positive? then "the #{Copy.money(cents)} already off your wallet for the #{credit} not used stays off. It isn't taken again."
        else "the #{credit} not used can't be booked and pays you nothing. Nothing comes off your wallet."
        end
        [ "#{package_payment} isn't coming back", "#{not_won(@data.fetch('payer_name'), "payment for #{package_title}")} #{what}", "/wallet" ]
      end

      # "Sarah disputed the payment for 10 hours of tennis"
      def package_disputed = "#{Copy.first_name(@data.fetch('payer_name'))} disputed the payment for #{package_title}"

      # The payer: the credit they hadn't used can't be booked, and they owe for what they used (Student::CardPage).
      def package_payment_taken_back
        minutes, owed = @data.values_at("minutes", "owed_cents").map(&:to_i)
        refunded = @data["refunded"]
        [ refunded ? "Payment refunded" : "#{package_payment} taken back",
          [ "#{refunded ? 'HiCoach refunded' : 'Your bank took back'} the #{Copy.money(@data.fetch('price_cents'))} you paid for #{package_title} with #{package_coach}.",
            ("Your #{Copy.duration(minutes)} of unused credit#{of_a_lesson} can't be booked." if minutes.positive?),
            ("You owe #{Copy.money(owed)} for the credit you used, and can't book until it is paid. " \
             "Message HiCoach on WhatsApp at #{WhatsappNumber.hicoach} to pay it." if owed.positive?) ]
            .compact.join(" "),
          "/my/packages" ]
      end

      def package_payment_given_back
        minutes, owed = @data.values_at("minutes", "owed_cents").map(&:to_i)
        [ @data["purchase_id"] ? "Package credit is back" : "Credit is back",
          [ "Your bank gave back the #{Copy.money(@data.fetch('price_cents'))} you paid for #{package_title} with #{package_coach}.",
            ("Your #{Copy.duration(minutes)} of credit#{of_a_lesson} can be booked again." if minutes.positive?),
            ("You no longer owe #{Copy.money(owed)} for the credit you used." if owed.positive?) ].compact.join(" "),
          "/my/packages" ]
      end

      # While they owe something no package can be bought: that is said, and opened, instead.
      def owed_first = Student::CardPage.owed_before_buying(@notification.user)
      def buy_again_address = package_link && (owed_first ? WebAddress.url(Student::CardPage::WEB_PATH) : package_link)

      def package_link = (package_link_screen(@data["link_url"]) if @data["link_url"])

      # Credit for money taken early (Payments::TakenEarly) has no hours of its own: "1 h of tennis credit".
      def package_title = @data["credit_title"] || Copy.package_title(@data.fetch("hours"), @data.fetch("sport_name"))
      def package_payment = @data["credit_title"] ? "Payment" : "Package payment"
      # The payment for a lesson, and the credit it was given back as (Payments::CreditGivenBack).
      def of_a_lesson = (" given back for it" unless @data["purchase_id"])
      def package_coach = Copy.first_name(@data.fetch("coach_name"))
    end
  end
end
