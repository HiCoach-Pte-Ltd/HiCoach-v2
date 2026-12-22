module Student
  # "Your card", hicoach.app/account/card and the app's screen (design/student, Card, Card-none and Card-owed;
  # spec, "Saving a card" and "A lesson that is still unpaid"): the login's own card, what it still owes, and
  # every sentence, so the page and the app say the same and work none out. A card and what is owed belong to
  # one login: another parent of the same child sees their own.
  class CardPage
    TITLE = "Your card".freeze
    # After Pay now took everything that was owed.
    PAID = "Paid. Thank you.".freeze
    # The link beside an owed line whose payment the bank wants to approve with the person.
    APPROVE = "Approve it with your bank".freeze
    # The add button while Airwallex's card form opens.
    OPENING = "Opening the card form".freeze
    # When Airwallex's card form fails without saying why.
    FORM_FAILED = "That card couldn't be saved. Check the details and try again.".freeze
    # The app opened in a browser can't show Airwallex's card screen (it is for iPhone and Android only), so
    # there it says this, with a link to this page on hicoach.app (WEB_PATH).
    BROWSER = "The app can't open the card form in a browser. Add or change your card on hicoach.app.".freeze
    WEB_PATH = "account/card".freeze
    BLOCKED = "You can't book another lesson until this is paid.".freeze
    # On Home, which says that something is owed and leads here (Recommended: Claude's choice, 22 Dec 2026).
    OWED_BUTTON = "See what's owed".freeze

    # Whether the page that sent the person here is a package's, hicoach.app/p/CODE.
    def self.package?(path) = path.to_s.start_with?("/p/")
    def self.back_label(path) = package?(path) ? "Back to the package" : "Back to your booking"

    # What Pay now did. approve: the lesson or class place whose payment the bank wants to approve with the
    # person, on its own page; notice: PAID; refusal: the code of the sentence when something still isn't paid.
    Paid = Data.define(:approve, :notice, :refusal)

    # The card form finished: the card is kept if Airwallex says it passed (Payments::SaveCard), and it pays
    # what is still owed at once. If Airwallex can't be reached for that just now the card is still saved, and
    # the page goes on saying what is owed. Sent again, the same card is answered and nothing is paid twice.
    # Returns the PaymentCard. Raises Requests::Refused (card_not_saved, card_not_singapore) or Payments::Unavailable.
    def self.save(user, intent_id:, now:)
      card = Payments::SaveCard.new(user, intent_id: intent_id, now: now).call
      begin
        Payments::Unpaid.pay(user, now: now)
      rescue Payments::Unavailable => e
        Rails.logger.warn("Card page: #{e.message}")
      end
      card
    end

    # Pay now: tries what the login still owes on its saved card (Payments::Unpaid.pay). Sent again, nothing is
    # owed any more and nothing is tried. Raises Payments::Unavailable; what was paid before that stays paid.
    def self.pay(user, now:)
      charges = Payments::Unpaid.pay(user, now: now)
      waiting = charges.reject(&:paid?).find { _1.subject.card_payments.exists?(status: "needs_action") }
      return Paid.new(approve: waiting.subject, notice: nil, refusal: nil) if waiting
      return Paid.new(approve: nil, notice: nil, refusal: "payment_not_taken") unless charges.all?(&:paid?)

      Paid.new(approve: nil, notice: (PAID if charges.any?), refusal: nil)
    end

    # What Home says about it: {title: "S$80 to pay", line:, button:}; nil with nothing owed, and while payments
    # are off, when nobody is kept from booking (BookingPage).
    def self.on_home(user, now:)
      return unless Payments.on? && UnpaidCharge.owing_by?(user)

      { title: new(user, now: now).owed_title, line: BLOCKED, button: OWED_BUTTON }
    end

    # The login's saved card, expired or not; nil with none.
    attr_reader :card
    # The login's UnpaidCharges still owing, oldest first.
    attr_reader :owed

    def initialize(user, now:)
      @card = user.payment_cards.active.first
      @expired = @card&.expired?(Credits.today(now)) || false
      @owed = UnpaidCharge.owing.where(payer: user)
                          .includes(:lesson, group_class_place: :group_class, package_purchase: { coach_profile: :user })
                          .order(:created_at).to_a
      # What a card can pay. The credit used from a package whose payment the bank took back is paid to
      # HiCoach another way (Payments::Unpaid.pay).
      @by_card = @owed.reject(&:for_package?)
    end

    def expired? = @expired
    # A card Pay now can try.
    def usable? = !@card.nil? && !@expired

    def expiry_line = "Expires #{@card.expiry_label}"
    def expired_line = ("This card has expired. Add a new one to keep booking lessons." if @expired)
    # package: they came from a package they are buying.
    def none_line(package: false)
      return if @card
      return "Packages are paid by card. Add yours once and it is used for every package you buy and lesson you book." if package

      "Lessons are paid by card. Add yours once and it is used for every lesson you book."
    end
    def add_button = @card ? "Use a different card" : "Add a card"

    # The amber box's heading, as the drawing has it: "S$80 to pay".
    def owed_title = "#{Copy.money(@owed.sum(&:amount_cents))} to pay"

    # Only with a card to try, and something a card can pay.
    def pay_button = ("Pay #{Copy.money(@by_card.sum(&:amount_cents))} now" if usable? && @by_card.any?)

    def owed_hint
      return BLOCKED if @by_card.empty?

      "#{BLOCKED} " \
        "#{usable? ? 'Pay now with your card, or use a different card: it is taken from the card you add.' : 'It is taken from the card you add.'}"
    end

    # "S$80 for your lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined." For a package whose
    # payment the bank took back: "S$366.04 for the credit you used with Daniel isn't paid: your bank took back
    # the payment for the package. Message HiCoach on WhatsApp at +65 9737 5966 to pay it."
    def line(charge)
      return package_line(charge) if charge.for_package?

      "#{Copy.money(charge.amount_cents)} for your #{charge.noun} on #{Copy.day_time(charge.occasion.starts_at)} isn't paid: #{charge.why}."
    end

    # Whether "Message HiCoach" shows: a package's debt is paid by writing to HiCoach (package_line).
    def message_hicoach? = owed.any?(&:for_package?)

    # Whether the bank wants to approve this one's payment with the person (APPROVE).
    def approve?(charge) = charge.reason == "needs_approval"

    # The three facts under the button (spec, "Student screens in the phone app"): nothing is taken, unless
    # something is owed; HiCoach never sees the number; only Singapore cards.
    def facts_line = "#{'Nothing is taken when you add a card. ' if @by_card.empty?}#{Payments::PageBand::SAFE}"

    private

    def package_line(charge)
      coach = Copy.first_name(charge.coach_profile.user.name)
      "#{Copy.money(charge.amount_cents)} for the credit you used with #{coach} isn't paid: #{charge.why}. " \
        "Message HiCoach on WhatsApp at #{WhatsappNumber.hicoach} to pay it."
    end
  end
end
