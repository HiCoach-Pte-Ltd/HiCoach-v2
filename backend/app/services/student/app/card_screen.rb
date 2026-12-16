module Student
  module App
    # "Your card" as the app shows it (piece A5; drawings design/student, Card, Card-none and Card-owed):
    # hicoach.app's page (CardPage), every sentence as it writes it. The login's own card and what it owes; a
    # second parent sees theirs, never the other's. While payments are off there is nothing but off_line.
    class CardScreen
      PATH = "/api/v1/student/card".freeze
      # The screen while payments are off (no Airwallex keys): one sentence, and nothing to press.
      OFF = { payments_on: false, title: CardPage::TITLE, off_line: Copy.refusal("cards_off"), card: nil, none_line: nil, owed: nil,
              add_button: nil, opening_label: nil, form_failed_line: nil, facts_line: nil }.freeze

      # The Account tab's row: the saved card as its line, nil with none. No row while payments are off.
      def self.row(user)
        { label: CardPage::TITLE, line: user.payment_cards.active.first&.label, api_path: PATH } if Payments.on?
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
        { payments_on: true, title: CardPage::TITLE, off_line: nil, card: card(page), none_line: page.none_line, owed: owed(page),
          add_button: page.add_button, opening_label: CardPage::OPENING, form_failed_line: CardPage::FORM_FAILED,
          facts_line: page.facts_line }
      end

      private

      # HiCoach keeps the brand, the last 4 digits and the expiry, never the number.
      def card(page)
        card = page.card
        return unless card

        { label: card.label, brand: card.brand, last4: card.last4, expiry: card.expiry_label, expiry_line: page.expiry_line,
          expired: page.expired?, expired_line: page.expired_line }
      end

      # What is owed, in the amber box: nil with nothing owed. pay_button is nil without a card to try.
      def owed(page)
        return if page.owed.empty?

        { title: page.owed_title, lines: page.owed.map { { line: page.line(_1), approve: (self.class.approve(_1.subject) if page.approve?(_1)) } },
          hint: page.owed_hint, pay_button: page.pay_button }
      end
    end
  end
end
