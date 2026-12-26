module Payments
  # The page where a student pays (web/payments; the student pages' look, piece 6b): the coach's photo and name
  # in the Ink band, what is paid for under it ("Tennis lesson", or the class's name), then the fact rows.
  # Included by Approval (and so ClassApproval) and MonthApproval, which give occasion, when_line, learner_name,
  # amount_cents and reason, and the page's sentences (title, money_line, deadline_line, button_label). The
  # sentences every such page has are here, so hicoach.app's page and the app's screen say the same.
  module PageBand
    # The button while Airwallex's form opens, and the way out.
    OPENING = "Opening the payment form".freeze
    NOT_NOW = "Not now".freeze
    # The button once the form is finished, until the next page opens.
    CHECKING = "Checking with your bank".freeze
    # When HiCoach can't be reached: as the form opens, and once it is finished, with the button that asks again.
    LOST = "HiCoach couldn't be reached. Check your connection, then try again.".freeze
    UNCHECKED = "The form is finished, but HiCoach couldn't be reached to check it. Check your connection, then press Check again.".freeze
    CHECK_AGAIN = "Check again".freeze
    # In place of the button on hicoach.app without JavaScript, which Airwallex's form needs.
    NO_SCRIPT = "To approve this payment, turn on JavaScript in your browser.".freeze
    # When Airwallex's script couldn't be had: no connection, or an ad blocker.
    BLOCKED = "The payment form didn't load. Check your connection, or turn off your ad blocker for this page, then try again.".freeze
    # When Airwallex's form, for a card, a payment or PayNow, hasn't appeared after 15 seconds.
    SLOW = "This is taking too long to open. Check your connection, or turn off your ad blocker for this page, then try again. If it keeps happening, message HiCoach " \
           "on WhatsApp at #{WhatsappNumber.hicoach}.".freeze
    # The app opened in a browser can't show Airwallex's screen (it is for iPhone and Android only), so there
    # it says this, with a link to this page on hicoach.app.
    BROWSER = "The app can't open your bank's approval in a browser. Approve this payment on hicoach.app.".freeze
    # Where a card's details go, wherever one is typed: "Your card" says it too (Student::CardPage).
    SAFE = "Your card details go straight to Airwallex, the payment company HiCoach uses. HiCoach never sees your " \
           "card number. Only cards issued in Singapore are taken.".freeze

    # In place of the payment, when nothing is waiting any more.
    # One that was cancelled says so: the email asking for the approval can be opened long after.
    def nothing_line = "#{gone_line} There is nothing to approve for this #{noun}.".strip
    def gone_line = nil

    # The same while staff have stopped the cards (Paused): starting it would be refused.
    # Recommended: Claude's choice, 24 Dec 2026.
    CLOSED = "It can't be approved while HiCoach is closed.".freeze
    def closed_line = "HiCoach is closed for a short while. This payment can't be made until it is open again."
    # Whether the page has the payment and its button; else it has instead_line.
    def offered? = !reason.nil? && !Paused.stops_paying?(@user)
    def instead_line = reason ? closed_line : nothing_line

    # Under the button: SAFE, and on the test site that only test cards work.
    def self.safe_line = "#{SAFE}#{' This test site only takes test cards.' if Payments.gateway.env == 'sandbox'}"
    def safe_line = PageBand.safe_line

    # Refuses a start whose page said another amount than is paid now. shown_cents: amount_cents as the page was drawn;
    # nil from an app build that doesn't send it, and then nothing is compared.
    private def check_shown!(shown_cents, cents = amount_cents)
      refuse("amount_changed") if shown_cents.present? && shown_cents.to_s != cents.to_s
    end

    def coach_name = occasion.coach_profile.user.name
    def coach_photo_url = occasion.coach_profile.photo_link
    def about = coach_name
    def who_line = occasion.is_a?(GroupClass) ? occasion.shown_title : Coach::LessonDetailLines.title(occasion)

    def rows
      [ [ "When", when_line ], ([ "For", learner_name ] if learner_name),
        ([ "Amount", Copy.money(amount_cents) ] if reason) ].compact
    end
  end
end
