module Student
  module App
    # "Your card" as the app shows it (piece A5; drawings design/student, Card, Card-none and Card-owed):
    # hicoach.app's page (CardPage), every sentence as it writes it. The login's own card and what it owes; a
    # second parent sees theirs, never the other's. While payments are off there is nothing but off_line.
    #
    # The app opened in a browser can't show Airwallex's card screen, so a card can't be added or changed
    # there: in place of the add button it shows browser_line, with web_url, this page on hicoach.app. The
    # saved card, what is owed and Pay now need no card screen and work there too.
    class CardScreen
      PATH = "/api/v1/student/card".freeze
      # The screen while payments are off (no Airwallex keys): one sentence, and nothing to press.
      OFF = { payments_on: false, title: CardPage::TITLE, off_line: Copy.refusal("cards_off"), card: nil, none_line: nil, owed: nil, last_failed: nil, shown_cents: nil,
              add_button: nil, opening_label: nil, form_failed_line: nil, facts_line: nil, browser_line: nil, web_url: nil, wallets: [] }.freeze

      def self.web_url = WebAddress.url(CardPage::WEB_PATH)

      # The Account tab's row: the saved card as its line, nil with none. No row while payments are off.
      def self.row(user)
        return unless Payments.on?

        { label: CardPage::TITLE, line: user.payment_cards.active.first&.label, api_path: PATH, browser_line: CardPage::BROWSER,
          web_url: web_url }
      end

      # What Pay now did (CardPage.pay): the website's notice, the payment the bank wants to approve with the
      # person, and the screen as it now is.
      def self.paid(result, user, now:)
        { notice: result.notice, approve: result.approve&.then { approve(_1) }, screen: new(user, now: now).call }
      end

      # The app's own screen where the bank approves a payment for a lesson or a place in a class (PaymentScreen).
      def self.approve(subject)
        { kind: PaymentScreen.kind(subject), id: subject.id, label: CardPage::APPROVE, api_path: PaymentScreen.path(subject) }
      end

      def initialize(user, now:)
        @user = user
        @now = now
      end

      def call
        return OFF unless Payments.on?

        page = CardPage.new(@user, now: @now)
        { payments_on: true, title: CardPage::TITLE, off_line: nil, card: card(page), none_line: page.none_line, owed: owed(page), last_failed: last_failed(page),
          shown_cents: page.shown_cents,
          add_button: page.add_button, opening_label: CardPage::OPENING, form_failed_line: CardPage::FORM_FAILED,
          facts_line: page.facts_line, browser_line: CardPage::BROWSER, web_url: self.class.web_url, wallets: wallets }
      end

      private

      # Apple Pay and Google Pay beside the add button, each once it is switched on; the app shows its own phone's.
      # Apple's sheet is told the countries HiCoach takes cards from. Google's can't be told in the app (Airwallex's
      # package has no option for it), so there only the server's check stops a foreign card (Payments::SaveCard).
      def wallets
        merchant_id = ::Payments.app_apple_merchant_id
        [ (wallet("apple_pay").merge(merchant_id: merchant_id, countries: ::Payments.card_countries, later_line: CardPage::WALLET_LATER) if merchant_id),
          (wallet("google_pay") if ::Payments.app_google_pay?) ].compact
      end

      def wallet(kind)
        name = PaymentCard::WALLETS.fetch(kind)
        { kind: kind, label: "Pay with #{name}", merchant_name: "HiCoach", failed_line: CardPage.wallet_failed(name) }
      end

      # HiCoach keeps the brand, the last 4 digits and the expiry, never the number.
      def card(page)
        card = page.card
        return unless card

        { label: card.label, brand: card.brand, last4: card.last4, expiry: card.expiry_label, expiry_line: page.expiry_line,
          expired: page.expired?, expired_line: page.expired_line }
      end

      # The last payment, when it didn't go through, with the app's screen of what it was for; nil otherwise.
      def last_failed(page)
        failed = page.last_failed
        return unless failed

        lesson = failed.subject.is_a?(Lesson)
        { title: failed.title, line: failed.line, button: failed.button,
          address: lesson ? "/my/lessons/#{failed.subject.id}" : "/my/classes/#{failed.subject.group_class_id}" }
      end

      # What is owed, in the amber box: nil with nothing owed. pay_button is nil without a card to try.
      def owed(page)
        return if page.owed.empty?

        { title: page.owed_title, lines: page.owed.map { { line: page.line(_1), approve: (self.class.approve(_1.subject) if page.approve?(_1)) } },
          hint: page.owed_hint, pay_button: page.pay_button,
          help: ({ label: WhatsappNumber::MESSAGE_HICOACH, url: WhatsappNumber.hicoach_url } if page.message_hicoach?) }
      end
    end
  end
end
