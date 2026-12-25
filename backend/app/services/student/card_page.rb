module Student
  # "Your card", hicoach.app/account/card and the app's screen (design/student, Card, Card-none and Card-owed;
  # spec, "Saving a card" and "A lesson that is still unpaid"): the login's own card, what it still owes, and
  # every sentence, so the page and the app say the same and work none out. A card and what is owed belong to
  # one login: another parent of the same child sees their own.
  class CardPage
    TITLE = "Your card".freeze
    # After a card was added and nothing was owed.
    SAVED = "Your card is saved.".freeze

    # The way back at the top, by the page that sent the person here (return_to): a class's or a package's link, the
    # Home, or a booking (a coach's booking page, a lesson link, a week to pick another time for).
    def self.back_label(return_to)
      case return_to
      when nil then "Account"
      when %r{\A/g/} then "Back to the class"
      when %r{\A/p/} then "Back to the package"
      when "/home" then "Home"
      else "Back to your booking"
      end
    end

    # The link beside an owed line whose payment the bank wants to approve with the person.
    APPROVE = "Approve it with your bank".freeze
    # The add button while Airwallex's card form opens.
    OPENING = "Opening the card form".freeze
    # When Airwallex's card form fails without saying why.
    FORM_FAILED = "That card couldn't be saved. Check the details and try again.".freeze
    # The button once the form is finished, until the next page opens.
    SAVING = "Saving your card".freeze
    # In place of the add button on hicoach.app without JavaScript, which Airwallex's form needs.
    NO_SCRIPT = "To add a card, turn on JavaScript in your browser.".freeze
    # The app opened in a browser can't show Airwallex's card screen (it is for iPhone and Android only), so
    # there it says this, with a link to this page on hicoach.app (WEB_PATH).
    BROWSER = "The app can't open the card form in a browser. Add or change your card on hicoach.app.".freeze
    WEB_PATH = "account/card".freeze
    BLOCKED = "You can't book another lesson until this is paid.".freeze
    # While HiCoach is closed for a short while (Paused), in place of a button it would refuse.
    # Recommended: Claude's choice, 24 Dec 2026.
    PAY_LATER = "You can pay it once HiCoach is open again.".freeze
    ADD_LATER = "You can add a card once HiCoach is open again.".freeze
    CHANGE_LATER = "You can use a different card once HiCoach is open again.".freeze
    # On Home, which says that something is owed and leads here (Recommended: Claude's choice, 22 Dec 2026).
    OWED_BUTTON = "See what's owed".freeze

    # Whether the page that sent the person here is a package's, hicoach.app/p/CODE.
    def self.package?(path) = path.to_s.start_with?("/p/")

    # What Pay now, or a new card, did about what was owed. approve: the lesson or class place whose payment the
    # bank wants to approve with the person, on its own page; notice: paid_line; refusal: the code of the sentence
    # when something still isn't paid. All nil when nothing was owed.
    Paid = Data.define(:approve, :notice, :refusal)
    NOTHING_OWED = Paid.new(approve: nil, notice: nil, refusal: nil)
    Saved = Data.define(:card, :paid)

    # After what was owed was taken: "S$80 paid. Thank you."
    def self.paid_line(cents) = "#{Copy.money(cents)} paid. Thank you."

    # The card form finished: the card is kept if Airwallex says it passed (Payments::SaveCard), and it pays
    # what is still owed at once. If Airwallex can't be reached for that just now the card is still saved, and
    # the page goes on saying what is owed. Sent again, the same card is answered and nothing is paid twice.
    # shown_cents: what the page said is owed, as pay takes it: when that changed, the card is kept and pays nothing.
    # While staff have stopped the cards (Paused) it pays nothing: what is owed stays on the page.
    # Returns Saved: the PaymentCard, and what became of what was owed. Raises Requests::Refused (card_not_saved,
    # card_not_singapore) or Payments::Unavailable.
    def self.save(user, intent_id:, now:, shown_cents: nil)
      card = Payments::SaveCard.new(user, intent_id: intent_id, now: now).call
      Saved.new(card: card, paid: Paused.stops_paying?(user) ? NOTHING_OWED : pay(user, now: now, shown_cents: shown_cents))
    rescue Payments::Unavailable => e
      raise unless card

      Rails.logger.warn("Card page: #{e.message}")
      Saved.new(card: card, paid: Paid.new(approve: nil, notice: nil, refusal: "card_hold_unavailable"))
    end

    # Before "Your card" is shown with none saved, and before a form opens: a card Airwallex approved whose answer
    # HiCoach never got is taken over, so nobody adds it twice (Payments::LostPermissions). It pays nothing by
    # itself: what is owed shows with Pay now. Returns the card found, or nil, also when Airwallex can't be asked.
    def self.find_lost(user, now:)
      Payments::LostPermissions.new(user, now: now).find_card
    rescue Payments::Unavailable => e
      Rails.logger.warn("Card page: #{e.message}")
      nil
    end

    # The same as the page opens: only for someone with no card.
    def self.find_lost_on_opening(user, now:)
      find_lost(user, now: now) if Payments.on? && !user.payment_cards.active.exists?
    end

    # Pay now: tries what the login still owes on its saved card (Payments::Unpaid.pay). Sent again, nothing is
    # owed any more and nothing is tried. Nor is it when what is owed isn't shown_cents any more (refusal
    # amount_changed). A card Airwallex itself refuses is said as a bank's no is: trying it again in a minute can't help.
    # Raises Payments::Unavailable when it is anything else; what was paid before that stays paid.
    def self.pay(user, now:, shown_cents: nil)
      charges = Payments::Unpaid.pay(user, now: now, shown_cents: shown_cents)
      return Paid.new(approve: nil, notice: nil, refusal: "amount_changed") if charges.nil?
      return NOTHING_OWED if charges.empty?

      waiting = charges.reject(&:paid?).find { _1.subject.card_payments.exists?(status: "needs_action") }
      return Paid.new(approve: waiting.subject, notice: nil, refusal: nil) if waiting
      unpaid = charges.reject(&:paid?)
      return Paid.new(approve: nil, notice: nil, refusal: unpaid.all? { let_go?(_1, now) } ? "payment_let_go" : "payment_not_taken") if unpaid.any?

      taken = charges.sum { _1.subject.card_payments.where(status: "charged").sum(:charged_cents) }
      Paid.new(approve: nil, notice: paid_line(taken), refusal: nil)
    rescue Payments::CardRefused => e
      Rails.logger.warn("Card page: #{e.message}")
      Paid.new(approve: nil, notice: nil, refusal: "payment_not_taken")
    end

    # Whether the payment this press started was let go and not refused: Pay now pressed on another screen at the same
    # moment lets it go and starts its own, which can still go either way.
    def self.let_go?(charge, now)
      tried = charge.subject.card_payments.where(created_at: now..).order(:created_at).last
      tried.present? && tried.status != "failed"
    end
    private_class_method :let_go?

    # What Home says about it: {title: "S$80 to pay", line:, button:}; nil with nothing owed, and while payments
    # are off, when nobody is kept from booking (BookingPage).
    def self.on_home(user, now:)
      return unless Payments.on? && UnpaidCharge.owing_by?(user)

      { title: new(user, now: now).owed_title, line: BLOCKED, button: OWED_BUTTON }
    end

    # Said in place of "You can buy it again" while something is owed, as nobody can buy a package then (Packages::Buy):
    # "You have S$366.04 to pay before you can buy a package: see Your card." Else nil. Your card says what each part
    # is for and how it is paid (line). Recommended: Claude's choice, 24 Dec 2026.
    def self.owed_before_buying(user)
      return unless Payments.on? && UnpaidCharge.owing_by?(user)

      "You have #{Copy.money(UnpaidCharge.owing.where(payer: user).sum(:amount_cents))} to pay before you can buy a package: see Your card."
    end

    # What Home says about a card that has expired while something booked is still to be held on it:
    # {title:, line:, button:}; nil otherwise. A hold on an expired card is still tried, and a refused one
    # cancels the lesson (Payments::HoldFailed), so it is said before that day.
    def self.expired_on_home(user, now:)
      return unless Payments.on?

      risk = new(user, now: now).expired_risk
      { title: "Your card has expired", line: "Add a new one, or #{risk}.", button: "Change your card" } if risk
    end

    # The same for someone who has no card here, or a moved one that was declined, and a
    # lesson booked that is cancelled without one: the soonest, and by when (Payments::CardGrace). Their pages said "Booked" and nothing else
    # until the lesson was gone. Before it comes one that goes ahead and that nothing has paid for yet, in the first 2 days
    # after the move (CardGrace.goes_ahead_unpaid). Recommended: Claude's choice, 24 Dec 2026.
    # shortcut: reads their booked lessons one by one; a login has a few weeks of them.
    def self.missing_on_home(user, now:)
      return unless Payments.on? && (Payments::PlaceHold.card_for(user).nil? || CardPayment.exists?(payer: user, status: "failed"))

      booked = Lesson.where(payer: user, status: "confirmed").where("starts_at > ?", now).order(:starts_at)
                     .includes(:payer, :learner, coach_profile: :user).to_a
      unpaid = booked.lazy.filter_map { |lesson| Payments::CardGrace.goes_ahead_unpaid(lesson, now)&.merge(lesson: lesson) }.first
      first, later = booked.lazy.select { Payments::CardGrace.needs_card_by(_1, now) }.first(2)
      return unless unpaid || first

      declined = unpaid ? unpaid[:declined] : Payments::CardGrace.declined?(first)
      { title: declined ? "Your card was declined" : "Add your card",
        line: [ (unpaid_line(user, unpaid) if unpaid), (cancelled_line(user, first, now) if first), ("Later lessons need it too." if later) ].compact.join(" "),
        button: declined ? "Change your card" : "Add a card" }
    end

    def self.unpaid_line(user, ask)
      "#{their_lesson(user, ask[:lesson])} isn't paid for yet. It goes ahead. Add #{ask[:declined] ? 'another' : 'your'} card, " \
        "and #{Copy.money(ask[:amount_cents])} is taken when it ends."
    end

    def self.cancelled_line(user, lesson, now)
      "#{their_lesson(user, lesson)} is cancelled if there is no #{"working " if Payments::CardGrace.declined?(lesson)}card by " \
        "#{Copy.day_time(Payments::CardGrace.needs_card_by(lesson, now))}."
    end

    def self.their_lesson(user, lesson)
      "#{Emails.whose(lesson.learner, user).upcase_first} lesson with #{Copy.first_name(lesson.coach_profile.user.name)} on #{Copy.day_time(lesson.starts_at)}"
    end
    private_class_method :unpaid_line, :cancelled_line, :their_lesson

    # The login's saved card, expired or not; nil with none.
    attr_reader :card
    # The login's UnpaidCharges still owing, oldest first.
    attr_reader :owed

    def initialize(user, now:)
      @user = user
      @now = now
      @card = user.payment_cards.active.first
      @expired = @card&.expired?(Credits.today(now)) || false
      @owed = UnpaidCharge.owing.where(payer: user)
                          .includes(lesson: [ :learner, { card_payments: %i[card_disputes left_over_payment] } ],
                                    group_class_place: [ :learner, :group_class, { card_payments: %i[card_disputes left_over_payment] } ],
                                    package_purchase: { coach_profile: :user })
                          .order(:created_at).to_a
      # What a card can pay. The credit used from a package whose payment the bank took back is paid to
      # HiCoach another way (Payments::Unpaid.pay).
      @by_card = @owed.reject(&:for_package?)
    end

    # Whether something they have booked still waits for its hold on a card.
    def to_hold? = lessons_to_hold? || class_places_to_hold?

    def expired? = @expired
    # A card Pay now can try.
    def usable? = !@card.nil? && !@expired

    def expiry_line = "Expires #{@card.expiry_label}"
    def expired_line = ("This card has expired. Add a new one#{expired_risk ? ", or #{expired_risk}" : ' to keep booking lessons'}." if @expired)

    # What an expired card can cost: "your booked lessons may be cancelled". Nil with nothing booked that is still
    # to be held on it.
    def expired_risk
      return @expired_risk if defined?(@expired_risk)

      @expired_risk = if !@expired then nil
      elsif lessons_to_hold? then "your booked lessons may be cancelled"
      elsif class_places_to_hold? then "your places in group classes may be given up"
      end
    end

    # For somebody from the old app who never saved a card here: the old one isn't on this page, and why. HiCoach doesn't
    # keep whether they had one. Recommended: Claude's choice, 24 Dec 2026.
    OLD_CARD = "If you had a card in the old HiCoach app, it didn't move over.".freeze

    # package: they came from a package they are buying. credit_with: the first name of the coach they are asking for
    # lessons, when they have credit with that coach, which pays first.
    def none_line(package: false, credit_with: nil)
      return if @card

      [ (OLD_CARD if @user.moved_from_v1? && @user.payment_cards.none?), paid_by_line(package, credit_with) ].compact.join(" ")
    end

    def paid_by_line(package, credit_with)
      return "Add your card once and it is used for every lesson you book, and for each package you pay for by card." if package && Payments.paynow?
      return "Packages are paid by card. Add yours once and it is used for every package you buy and lesson you book." if package

      "Lessons are paid by card#{", after any credit you have with #{credit_with}" if credit_with}. Add yours once and it is used for every lesson you book."
    end
    private :paid_by_line

    # Nil while HiCoach is closed and saves no card (facts_line says until when).
    def add_button = (@card ? "Use a different card" : "Add a card" unless saving_stopped?)

    # The amber box's heading, as the drawing has it: "S$80 to pay".
    def owed_title = "#{Copy.money(@owed.sum(&:amount_cents))} to pay"

    # What Pay now, or a card added here, takes, in cents: the page sends it back with either. 0 with nothing owed.
    def shown_cents = @by_card.sum(&:amount_cents)

    # Only with a card to try, something a card can pay, and the cards not stopped (Paused).
    def pay_button = ("Pay #{Copy.money(shown_cents)} now" if usable? && @by_card.any? && !paying_stopped?)

    def owed_hint
      return BLOCKED if @by_card.empty?
      return "#{BLOCKED} #{PAY_LATER}" if paying_stopped? || (saving_stopped? && !usable?)
      return "#{BLOCKED} Pay now with your card." if saving_stopped?

      "#{BLOCKED} " \
        "#{usable? ? 'Pay now with your card, or use a different card: it is taken from the card you add.' : 'It is taken from the card you add.'}"
    end

    # "S$80 for your lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined.", or "for Chloe's lesson", as
    # the notice and the email about it say. For a package whose
    # payment the bank took back: "S$366.04 for the credit you used with Daniel isn't paid: your bank took back
    # the payment for the package. Message HiCoach on WhatsApp at +65 9737 5966 to pay it."
    def line(charge)
      return package_line(charge) if charge.for_package?

      "#{Copy.money(charge.amount_cents)} for #{Emails.whose(charge.learner, @user)} #{charge.noun} on #{Copy.day_time(charge.occasion.starts_at)} isn't paid: #{charge.why}.#{disputed(charge)}"
    end

    # Else they'd read that nothing was paid, with S$80 gone from their card (Payments::Sync).
    def disputed(charge)
      money = charge.subject.card_payments.find { _1.paid_for_nothing? && _1.with_the_bank? }
      " The #{Copy.money(money.taken_cents)} you disputed with your bank doesn't pay for it." if money
    end
    private :disputed

    # Whether "Message HiCoach" shows: a package's debt is paid by writing to HiCoach (package_line).
    def message_hicoach? = owed.any?(&:for_package?)

    # Whether the bank wants to approve this one's payment with the person (APPROVE).
    def approve?(charge) = charge.reason == "needs_approval" && !paying_stopped?

    # For how long a payment that didn't go through is said, as Home says a package that didn't renew.
    FAILED_FOR = 4.weeks
    # What became of a payment, by Airwallex's word for it: only as much as that word says.
    FAILED_BY = {
      "issuer_declined" => "was declined by your bank", "authentication_declined" => "wasn't approved with your bank",
      "3ds_not_supported" => "couldn't be approved with your bank", "no_3ds_liability_shift" => "couldn't be approved with your bank",
      "card_brand_not_supported" => "couldn't be taken, as HiCoach doesn't take this kind of card"
    }.freeze
    Failed = Data.define(:title, :line, :subject, :button)

    # The last payment tried on the saved card, when it didn't go through: what for, when, and what the bank said. The
    # lesson or place it was for may be gone by then, and nothing else on this page would say why. Nil once a later
    # payment went through or the card was changed, and for what is owed, which has a line of its own.
    # Recommended: Claude's choice, 23 Dec 2026.
    def last_failed
      return unless @card

      last = CardPayment.where(payer: @user, payment_card: @card).where.not(status: %w[starting needs_action]).order(:created_at, :id).last
      return unless last&.status == "failed" && last.settled_at&.>=(@now - FAILED_FOR)
      return if @owed.any? { _1.subject == last.subject }

      Failed.new(title: "Your last payment didn't go through", subject: last.subject, button: "See the #{last.noun}",
                 line: "#{Copy.money(last.amount_cents)} for #{Emails.whose(last.learner, @user)} #{last.noun} on #{Copy.day_time(last.occasion.starts_at)} " \
                       "#{FAILED_BY.fetch(last.failure_code, 'was declined')} on #{Copy.day(last.settled_at)}. Nothing was taken.")
    end

    # The three facts under the button (spec, "Student screens in the phone app"): nothing is taken, unless
    # something is owed; HiCoach never sees the number; only Singapore cards. With a card, how it is taken off
    # (Recommended: Claude's choice, 23 Dec 2026): it can't be alone, so a booked lesson always has a card behind it.
    def facts_line
      return @card ? CHANGE_LATER : ADD_LATER if saving_stopped?

      [ (late_line || "Nothing is taken when you add a card." if @by_card.empty?), Payments::PageBand::SAFE,
        ("To take this card off, add another in its place or close your account." if @card) ].compact.join(" ")
    end

    private

    def paying_stopped? = Paused.stops_paying?(@user)
    def saving_stopped? = Paused.stops_saving?(@user)

    # What the next run of the jobs takes for a lesson cancelled while the cards were stopped, or nil: it isn't owed
    # yet, and a card added meanwhile pays it (Payments::WithoutCard; Recommended: Claude's choice, 25 Dec 2026).
    def late_line
      late = Payments::Charge.still_to_charge(now: @now, payer_id: @user.id, id: Payments::WithoutCard.cancelled.select(:id))
      return if late.empty?

      "#{Copy.money(late.sum { Lessons::Payment.new(_1, now: @now).card_cents })} for " \
        "#{late.one? ? 'a cancelled lesson' : "#{late.size} cancelled lessons"} is still to be taken from your card."
    end

    # Booked, still to come and with no hold yet.
    def lessons_to_hold? = Payments::CardStopped.lessons_to_hold(@user, @now).any?
    def class_places_to_hold? = Payments::CardStopped.places_to_hold(@user, @now).exists?

    def package_line(charge)
      coach = Copy.first_name(charge.coach_profile.user.name)
      "#{Copy.money(charge.amount_cents)} for the credit you used with #{coach} isn't paid: #{charge.why}. " \
        "Message HiCoach on WhatsApp at #{WhatsappNumber.hicoach} to pay it."
    end
  end
end
