module PackageLinks
  # What the student's package link page (hicoach.app/p/CODE) shows, and to whom (spec, "Payment
  # links" and "Lesson packages"). States:
  #   open           the package and its price as they are now; sign in, then buy
  #   other_account  open, but sent to another account (nothing of the package); sign out to switch
  #   yours          open, seen by the coach who sent it
  #   bought         bought, seen by the account that bought it: the credit it has
  #   bought_other   bought, seen by anyone else (no details)
  #   closed         the coach paused or deleted the package, or cancelled the link, or their account is switched off
  # Every sentence is written here; the view shows it as given.
  class Page
    AUTO_RENEW_LABEL = "Renew automatically".freeze
    RENEWAL_OFF_LINE = "Packages don't renew automatically at the moment. This one won't, ticked or not.".freeze
    OWES_LINE = "#{Copy::OWES} Pay it before you buy a package.".freeze
    CARD_LINE = "Packages are paid by card. Nothing is taken when you add your card.".freeze
    ADD_CARD_BUTTON = "Add a card to buy".freeze
    APPROVE_BUTTON = "Approve with your bank".freeze
    # In place of the bank's form once it has approved, while the money is taken and the credit given.
    FINISHING = "Your bank has approved it. Finishing your payment.".freeze
    # Under "Renew automatically": who says that it is about to renew, and where it is turned off. Someone who buys
    # on hicoach.app gets no notice, so their home page says it (Student::Home).
    TOLD_ON_HOME = "Your home page says when you have 1 hour left, and you can turn this off there.".freeze
    TOLD_IN_APP = "We tell you when you have 1 hour left. You can turn this off in Your packages.".freeze

    # The link can still be bought through: live, and its package's price not under today's fee.
    def self.open?(link) = live?(link) && link.package.on_sale?

    # Every reason a link closes but the fee: cancelled, bought, or its package paused or deleted. A
    # purchase already started is tested against its own fee (Packages::Buy.take).
    def self.live?(link) = !link.cancelled? && link.package.active? && !link.bought?

    # Whether this account may buy through the link: whoever the coach sent it to, else (a new
    # student) anyone signed in but the coach.
    def self.for_user?(link, user)
      return false if user.nil? || user.id == link.coach_profile.user_id
      return link.payer_id == user.id if link.payer_id

      true
    end

    PROMO_ROW = "Promo code".freeze
    PROMO_UNSET = "Add".freeze
    PROMO_BUTTON = "Apply".freeze

    attr_reader :link, :coach

    # promo_code: what the student typed in the "Promo code" row, if anything.
    def initialize(link, user, now:, promo_code: nil)
      @link = link
      @user = user
      @now = now
      @coach = link.coach_profile
      @package = link.package
      @promo = promo_code.to_s.strip.presence
    end

    def state
      @state ||= if self.class.open?(@link) && !coach_off?
        open_state
      elsif @link.bought?
        @link.purchase.payer_id == @user&.id ? :bought : :bought_other
      else
        :closed
      end
    end

    # Seen by the coach who sent it.
    def by_coach? = !@user.nil? && @user.id == @coach.user_id

    # Closed because the coach's account is switched off: the page offers other coaches.
    def coach_off? = !Identity::Access.bookable?(@coach)

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link
    def sport_name = @package.sport.name
    # Nil, and no button, while the coach's account is switched off: their page isn't there.
    def booking_path = Student::BookingPage.open_path(@coach)
    def book_button = ("Book a lesson with #{coach_first_name}" if booking_path)
    def path = "/p/#{@link.display_code}"

    def package_title = Copy.package_title(shown_hours, sport_name)

    def title
      {
        open: "#{package_title} with #{coach_name}",
        other_account: "This link is for another account",
        yours: "Your package link",
        bought: "Your package is bought",
        bought_other: "This package has been bought",
        closed: "This link has closed"
      }.fetch(state)
    end

    # The band's heading: what the package gives while it can be bought (the coach is beside it), else the title.
    def band_title = state == :open ? package_title : title

    # Beside the coach's photo in the band.
    def about = coach_name
    def who_line = nil

    # The sentence under the title, or nil.
    def intro
      case state
      when :other_account
        "#{coach_first_name} sent this package to another HiCoach account. Sign out, then sign in with the account it was sent to."
      when :yours then "This is what your student sees. They sign in and buy it here."
      when :bought then "#{coach_first_name} has been told. #{credit_line}"
      when :bought_other
        by_coach? ? "Your student bought it. Their credit is in your coach app." : "Sign in with the account that bought it to see the details."
      when :closed
        return "Nobody can buy through it. You can send a new one from your coach app." if by_coach?

        coach_off? ? Copy.refusal("coach_off") : "Ask #{coach_first_name} for a new link if you'd like to buy a package."
      end
    end

    def rows? = %i[open yours bought].include?(state)

    # Label and value pairs for the package: as it is now, or as it was bought. A deal shows the price itself, and while it
    # can be bought the page's title is the package.
    def rows
      [
        ([ "Package", package_title ] unless state == :open),
        ([ "Price", price_words ] unless deal),
        [ "Use it by", Copy.day_year(use_by) ]
      ].compact
    end

    # "S$955 · S$95.50 an hour"; bought with a promo code, "S$915 (S$40 off with SUMMER10)" (rule 16).
    private def price_words
      return "#{Copy.money(shown_price)} · #{an_hour(shown_price)}" unless purchase&.promo_code

      Copy.promo_price(purchase.due_cents, purchase.promo_off_cents, purchase.promo_code.code)
    end

    # A package priced as a discount off the coach's rate, while it can be bought (Joshua, 20 Dec 2026: "make
    # them feel like they are getting a deal by doing strike offs"): { was: "S$1,000" (crossed out), now: "S$900",
    # badge: "10% off", an_hour: "S$90 an hour", line: "You save S$100 on Daniel's S$100 hourly rate." }. Nil
    # without a discount.
    def deal
      return @deal if defined?(@deal)

      @deal = find_deal
    end

    # "S$90 an hour".
    def an_hour(cents) = "#{Copy.money((cents.to_f / shown_hours).round)} an hour"

    private def find_deal
      return unless %i[open other_account yours].include?(state) && @package.discounted?

      rate = @coach.coach_sports.find_by(sport_id: @package.sport_id)&.hourly_rate_cents
      was = rate && rate * @package.hours
      return unless was && was > @package.price_cents

      { was: Copy.money(was), now: Copy.money(@package.price_cents), badge: "#{@package.discount_percent}% off",
        an_hour: an_hour(@package.price_cents),
        line: "You save #{Copy.money(was - @package.price_cents)} on #{coach_first_name}'s #{Copy.money(rate)} hourly rate." }
    end

    # What the credit is for, under the rows of a link that can still be bought through.
    def terms
      "It pays for your #{sport_name.downcase} lessons in person with #{coach_first_name}, of any length, until it is used up. It can't be used for group classes. " \
        "Credit you haven't used or booked by #{Copy.day_year(use_by)} is lost, and it can't be refunded."
    end

    # While payments are off (a test site with no Airwallex keys) the credit is given without paying.
    def pays? = Payments.on?

    # A login HiCoach's staff stopped from booking (BookingStop).
    def stopped? = BookingStop.stopped?(@user)

    # HiCoach is closed for a short while (Paused), and buying would be refused.
    # Recommended: Claude's choice, 24 Dec 2026.
    PAUSED_LINE = "HiCoach is closed for a short while. You can buy this package once it is open again.".freeze
    def paused? = Paused.stops_buying?(@user)

    # Someone with a lesson that is still unpaid pays for it before buying.
    def owes? = pays? && UnpaidCharge.owing_by?(@user)

    # The same package is renewing for this login by itself, so there is nothing to buy (Packages::Renew).
    def renewing?
      return @renewing if defined?(@renewing)

      @renewing = Packages::Renew.under_way?(@package, @user, now: @now)
    end

    def renewing_line = Copy.refusal(Packages::Renew.under_way_code(@package, @user, now: @now))

    # Said before they buy it by hand: what else their card pays. The package renews at once when their booked lessons use
    # all of it (Packages::RenewsAgain). The same package they have already, with some of its credit left, still renews
    # once that is booked: in its last hour in Home's words (Packages::Renew#last_hour_line). One with all of its credit booked or
    # asked for doesn't: this purchase takes its place (Packages::Buy.stands_in_for_renewal), and that is said unless
    # something else is still taken beside the price.
    # asking: the page asks first and says what they have itself (have_line).
    def renews_too_line(asking: false)
      [ already_have_line || (Copy.package_left(left, now: @now) if have_some? && !asking),
        ("With \"#{AUTO_RENEW_LABEL}\" on, #{renews_again.words}" if renews_again.words) ].compact.join(" ").presence || in_place_line
    end

    # "Renew automatically" starts ticked (Joshua, 11 Dec 2026), but not when their booked lessons use all of the package:
    # it would renew in the same minute, for money the button doesn't name (M241).
    def auto_renew_starts_on? = offers_renewal? && renews_again.words.nil?

    # Whether the box is there: not while staff have renewals off (RenewalSwitch).
    def offers_renewal? = @offers_renewal ||= RenewalSwitch.on?

    private def renews_again
      @renews_again ||= state == :open && offers_renewal? ? Packages::RenewsAgain.call(@package, @user, now: @now) : Packages::RenewsAgain::NOTHING
    end

    # Credit of this package they haven't booked or asked for: they are asked before they pay for another
    # (Packages::Buy::HAVE_SOME).
    def have_some? = !@user.nil? && state == :open && pays? && left.minutes.positive?
    # What Pay asks about: that, one they just bought, or all of it booked since the page was opened (Packages::Buy#ask_first).
    def ask_another? = have_some? || (state == :open && pays? && !(just_paid || all_booked).nil?)
    def have_line
      return Copy.package_just_bought(just_paid, left: left.minutes) if just_paid

      left.minutes.positive? ? Copy.package_have_some(left, now: @now) : Copy.package_all_booked(all_booked, now: @now)
    end
    # On a page opened after they bought it or it renewed, for a day: once it isn't just bought Pay asks nothing there, and
    # lessons use all of it, so nothing else says that they have it. Information only. asking: the question above says it.
    BOUGHT_LATELY = 24.hours
    def bought_lately_line(asking: false)
      return if asking || state != :open || !pays? || left.minutes.positive? || all_booked.nil?

      Copy.package_booked_up(all_booked, now: @now) if all_booked.paid_at > @now - BOUGHT_LATELY
    end
    def have_minutes = left.minutes
    # Sent back with every press (Packages::Buy.latest_purchase); nil when nobody is signed in.
    def latest_purchase = @user && (@latest_purchase ||= Packages::Buy.latest_purchase(@package, @user))
    ANOTHER = "Buy another?".freeze
    def another_button = charges? ? "Buy another for #{Copy.money(quote.due_cents)}" : "Get another"

    private def all_booked = @all_booked ||= (Packages::Buy.all_booked(@package, @user) if @user)
    private def just_paid = @just_paid ||= (Packages::Buy.just_paid(@link, @user, now: @now) if @user)
    private def left = @left ||= Credits.package_balance(@package, @user, now: @now)

    private def already_have_line
      return unless @user && charges?

      line = still_to_renew.select { _1.credit_batch&.left_minutes&.positive? }.filter_map { renews_line(Packages::Renew.new(_1, now: @now)) }.first
      "You already have this package, and it renews automatically. #{line}" if line
    end

    # Home names the renewal's price while the last of its credit waits for the coach (Packages::Renew#last_hour_line).
    # "Before": once the coach accepts it renews, and a page still open would buy a second one.
    private def in_place_line
      return unless @user && charges? && still_to_renew.any? { Packages::Renew.new(_1, now: @now).price_soon_cents }

      "Buy it before #{coach_first_name} accepts, and it takes the place of the renewal."
    end

    private def still_to_renew
      @still_to_renew ||= PackagePurchase.paid.where(package: @package, payer: @user, auto_renew: true, renewed_at: nil).order(:paid_at).to_a
    end

    private def renews_line(renew)
      return renew.last_hour_line if renew.last_hour_line

      cents = renew.price_when_used_up_cents
      "Once its last hour is booked, #{Copy.money(cents)} is taken from your card." if cents
    end

    def card = @user&.usable_card(Credits.today(@now))
    def card_missing? = pays? && !@user.nil? && card.nil?
    def card_page = "/account/card?return_to=#{path}"

    # "Paying with Visa ending 4242", beside the card page's "Change".
    def paying_with = "Paying with #{card.label}"
    # Sent back with the press, so that no other card pays (Shown.check_card!).
    def shown_card = card.label

    # Under "Renew automatically" (Packages::Renew, which buys nothing once the price has gone up or the credit lasts shorter). A promo code comes off this purchase only, so the hint
    # says what a renewal costs before the student pays.
    def auto_renew_hint(told: TOLD_ON_HOME)
      [ "When your last hour is booked, we buy this package again, if #{coach_first_name}'s price is the same or lower. " \
        "If it has gone up, or the credit then lasts shorter, we ask you first.",
        ("#{quote.code.code} comes off this purchase only, so a renewal costs the full price, #{Copy.money(quote.price_cents)} today." if quote.code),
        told ].compact.join(" ")
    end

    # The "Promo code" row, only while this coach has a code running that works on packages (HiCoach's own
    # codes are for lessons only), or a code was typed, so why it can't be used is never left unsaid.
    def promo_row?
      state == :open && (!@promo.nil? || @coach.promo_codes.running(Credits.today(@now)).exists?(packages: true))
    end

    # The code in the row's field: the one typed, in capitals, while it can be used. A code that can't be
    # used is taken out, so the button says what pressing it then pays.
    def promo_code = quote.code&.code
    # What its box holds: a code that can't be used too, as typed, so a slip can be put right.
    def promo_typed = promo_code || @promo&.first(promo_max)

    # What the code typed takes off, "This package is S$915 (S$40 off with SUMMER10).", or nil.
    def promo_line
      "This package is #{Copy.promo_price(quote.due_cents, quote.off_cents, quote.code.code)}." if quote.code
    end

    # Why the code typed can't be used, or nil.
    def promo_refusal
      quote
      @promo_refusal
    end

    def promo_hint = "Type a code #{coach_first_name} gave you. What it takes off shows before you pay."

    # The most characters the field takes, as the booking page's.
    def promo_max = PromoCodes::MAX_TYPED

    # Whether pressing the button takes money from the saved card.
    def charges? = pays? && quote.due_cents.positive?

    def buy_button = charges? ? "Pay #{Copy.money(quote.due_cents)}" : "Get this package"

    # The button from the press until the next page opens.
    def buying_label = charges? ? "Paying #{Copy.money(quote.due_cents)}" : "Getting this package"

    # What the page says the package costs this login now, in cents: the figure in the button and in the
    # sentences beside it. The page and the app send it back with the press, and a press whose figure is no
    # longer the price is refused, not charged at a price nobody was shown (Packages::Buy).
    def shown_cents = quote.due_cents
    # The same of how long the credit lasts, which "Use it by" says, and of what renewing takes (Packages::Buy.shown).
    def shown = Packages::Buy.shown(@package, renews_again)

    # Under the button.
    def payment_line
      return "Payment comes in a later update: on this test site you get the credit without paying." unless pays?
      return "Nothing is taken from your card." unless charges?

      "#{Copy.money(quote.due_cents)} is taken from your card now#{bought_words}."
    end

    # What the money by the button is for: with the title, the one other place that says the package and its coach.
    private def bought_words = " for #{package_title} with #{coach_first_name}"

    # --- PayNow, on hicoach.app only (Packages::PayNow; spec, "PayNow at package checkout") ---

    PAYNOW_STEP = "Scan the code with your bank's app. On the phone you bank with, take a screenshot and open it from there.".freeze
    PAYNOW_AGAIN = "Get a new code".freeze
    OR_CARD_LINE = "Or pay by card. Nothing is taken when you add your card.".freeze

    def paynow? = Payments.paynow? && charges? && quote.code.nil?
    def paynow_button = "Pay #{Copy.money(quote.due_cents)} with PayNow"

    # In place of the button while a promo code is on.
    def paynow_refusal = (Copy.refusal("paynow_promo_code") if Payments.paynow? && charges? && !paynow?)

    # A renewal is charged to the saved card, however this purchase is paid.
    def paynow_renewal_line
      return unless paynow? && offers_renewal?

      card ? "A renewal is charged to #{card.label}." : "Paid by PayNow, this package won't renew by itself: that needs a saved card."
    end

    # Someone with no card has no "Promo code" row here (paynow?): a code works on the card they add.
    def card_line
      return CARD_LINE unless paynow?

      [ OR_CARD_LINE, ("A promo code works when you pay by card." if promo_row?) ].compact.join(" ")
    end

    def by_card_line = paynow? ? "If you pay by card, #{Copy.money(quote.due_cents)} is taken from it now#{bought_words}." : payment_line
    def another_by_card_button = paynow? ? "#{another_button} by card" : another_button
    def by_card_button = paynow? ? "Pay #{Copy.money(quote.due_cents)} by card" : buy_button

    # Money this login paid by PayNow that came too late, or for a link someone else had bought through by then
    # (Packages::Buy.send_back).
    def sent_back_line
      return unless @user

      tries = PackagePurchase.where(package_link: @link, payer: @user, paynow: true, status: "failed")
      failed, others = CardRefund.where(package_purchase: tries).partition(&:failed?)
      gone, going = others.partition(&:done?).map { |refunds| refunds.sum(&:amount_cents) }
      [ ("The #{Copy.money(gone)} you paid by PayNow went back to the bank account you paid from. It can take a few days to show." if gone.positive?),
        ("The #{Copy.money(going)} you paid by PayNow is going back to the bank account you paid from. It can take a few days to show." if going.positive?),
        *failed.group_by { CardRefund.not_sent([ _1 ], to: "the bank account you paid from") }
               .map { |why, those| "The #{Copy.money(those.sum(&:amount_cents))} you paid by PayNow #{why}." } ].compact.join(" ").presence
    end

    # Above Airwallex's form, and in the app's step, when the bank wants to approve the payment with the student.
    def approve_line
      price = quote.code ? Copy.promo_price(quote.due_cents, quote.off_cents, quote.code.code) : Copy.money(quote.due_cents)
      "Your bank wants you to approve this payment. #{price} is taken from your card once you have."
    end

    private

    def open_state
      return :yours if @user && @user.id == @coach.user_id

      @user.nil? || self.class.for_user?(@link, @user) ? :open : :other_account
    end

    def purchase = @link.purchase

    # The package's price for this login, through this link, with the code they typed (Packages::Quote). A
    # code that can't be used takes nothing off, and promo_refusal says why. Only someone who can buy here has
    # a code read.
    def quote
      @quote ||= begin
        Packages::Quote.call(@package, payer: @user, typed: (@promo if @user && state == :open), now: @now, link: @link)
      rescue PromoCodes::Refused => e
        @promo_refusal = e.message
        Packages::Quote.call(@package, payer: @user, typed: nil, now: @now)
      end
    end

    def shown_hours = purchase&.hours || @package.hours
    def shown_price = purchase&.price_cents || @package.price_cents

    # The last day the credit can be booked with: of the credit bought, or of credit bought today.
    def use_by
      purchase&.credit_batch&.expires_on || (Credits.today(@now) + @package.expiry_weeks.weeks)
    end

    # "You now have 7 h of tennis credit. It expires on 8 Dec 2027. Another 3 h is kept for your coming lessons.", or
    # "1 h of it expires on 1 Oct." when only part of it expires first. What
    # the buyer has with the coach. A package just bought pays for the lessons already booked first
    # (Credits::TopUp), which can take all of it: "5 h of tennis credit is kept for your coming lessons."
    def credit_line
      balance = Credits.balance(payer_id: @user.id, coach_profile_id: @coach.id, sport_id: purchase.sport_id, now: @now)
      kept = Copy.duration(kept_minutes) if kept_minutes.positive?
      if balance.none?
        kept_line = "#{kept} of #{sport_name.downcase} credit is kept for your coming lessons." if kept
        return [ kept_line, gone_line ].compact.join(" ").presence || "All of its credit has been used."
      end

      part = "#{Copy.duration(balance.expiring_minutes)} of it" if balance.expiring_minutes < balance.minutes
      [ "You now have #{Copy.duration(balance.minutes)} of #{sport_name.downcase} credit.",
        "#{part || 'It'} expires on #{Credits.expiry_day(balance.expires_on, @now)}.",
        ("Another #{kept} is kept for your coming lessons." if kept), gone_line ].compact.join(" ")
    end

    # Why credit of this purchase that no lesson used is gone: taken back by the bank (Packages::Chargeback), paid back
    # because the coach was removed (Packages::PayBack; Payments says how far that is), or past its last day. Else nil.
    def gone_line
      batch = purchase.credit_batch or return
      bank = purchase.card_disputes.select { Packages::Chargeback.taking?(_1) }.sum(&:credit_minutes)
      back, left = batch.paid_back_minutes - bank, batch.left_minutes
      [ ("Your #{Copy.duration(bank)} of unused credit can't be booked: your bank took back the payment for the package." if bank.positive?),
        ("The #{Copy.duration(back)} you didn't use can't be booked any more." if back.positive?),
        # Nothing goes back for a package a promo code made free.
        ("What goes back to you for it is in Account, under Payments." if back.positive? && purchase.card_refunds.any?),
        ("The #{Copy.duration(left)} you didn't use expired on #{Credits.expiry_day(batch.expires_on, @now)}." if left.positive? && batch.expires_on < Credits.today(@now))
      ].compact.join(" ").presence
    end

    # The credit reserved for lessons still to come, booked or asked for.
    def kept_minutes
      @kept_minutes ||= Lesson.where(payer: @user, coach_profile: @coach, sport_id: purchase.sport_id, status: Credits::Settle::BOOKED)
                              .where("ends_at > ?", @now).sum(:reserved_credit_minutes)
    end
  end
end
