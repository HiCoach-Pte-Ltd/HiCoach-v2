module Student
  module App
    # A package the coach sent, as the app shows it (spec, "Payment links" and "Lesson packages"): hicoach.app's
    # package link page (PackageLinks::Page), every sentence as it writes it. state is the page's: open, bought or
    # closed (the others are not this login's, and the API answers them "not found"). buy is there only while the
    # link can be bought: the "Renew automatically" box, what paying does, the button, and in blocked why this login
    # can't buy yet with the hicoach.app page that fixes it. web_url is the link's page on hicoach.app; chat_url the
    # chat with the coach there, until the app has its own (piece A8).
    class PackageLinkScreen
      PATH = "/api/v1/student/package_links".freeze

      # The states a login may read in the app: the link is theirs to buy, theirs and bought, or closed.
      STATES = %i[open bought closed].freeze

      def self.readable?(page, user) = STATES.include?(page.state) && PackageLinks::Page.for_user?(page.link, user)

      def initialize(page)
        @page = page
        @link = page.link
      end

      def call
        coach = @page.coach
        { code: @link.display_code, state: @page.state.to_s, title: @page.band_title, intro: @page.intro,
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          rows: (@page.rows.map { |label, value| { label: label, value: value } } if @page.rows?) || [],
          deal: @page.deal,
          terms: (@page.terms if open?), buy: (buy if open?),
          book_button: (@page.book_button if @page.state == :bought),
          web_url: @link.url, chat_url: WebAddress.url("chat/#{coach.slug}") }
      end

      # The bank's approval of the payment, in hicoach.app's words: POST setup_path with what buy was sent, open
      # Airwallex's screen with the session it answers, then POST pay_path {intent_id}.
      def approve
        { line: @page.approve_line, button: PackageLinks::Page::APPROVE_BUTTON, opening_label: Payments::PageBand::OPENING,
          failed_line: Copy.refusal("payment_not_approved"), facts_line: Payments::PageBand.safe_line,
          not_now_label: Payments::PageBand::NOT_NOW, setup_path: "#{PATH}/#{@link.display_code}/setup",
          pay_path: "#{PATH}/#{@link.display_code}/pay" }
      end

      # Asked before they pay for a package they still have credit of or just bought (Packages::Buy::HAVE_SOME): with yes, POST the same
      # again with have_minutes and latest_purchase as they are here.
      def another
        { title: PackageLinks::Page::ANOTHER, line: @page.have_line, button: @page.another_button,
          not_now_label: Payments::PageBand::NOT_NOW, have_minutes: @page.have_minutes,
          latest_purchase: @page.latest_purchase }
      end

      private

      def open? = @page.state == :open

      # api_path: POST it with {auto_renew, promo_code, shown_cents, shown, latest_purchase}; nil while blocked says what comes first.
      # shown_cents is the price the button and the lines here were written with, in cents: the app sends it back
      # as it got it, and a press whose figure is no longer the price is refused. shown is the same for how long
      # the credit lasts, and shown_card for the card. It, paying_with and card_url (its
      # "Change") only while the saved card pays something.
      def buy
        blocked = self.blocked
        card = @page.charges? && !blocked
        { api_path: ("#{PATH}/#{@link.display_code}/buy" unless blocked), blocked: blocked, shown_cents: @page.shown_cents, shown: @page.shown, latest_purchase: @page.latest_purchase,
          auto_renew: auto_renew,
          promo: (promo unless blocked),
          payment_line: [ *([ @page.bought_lately_line, @page.renews_too_line ] unless blocked), @page.payment_line ].compact.join(" "), paying_with: (@page.paying_with if card), shown_card: (@page.shown_card if card), card_url: (card_url if card),
          button: @page.buy_button }
      end

      # offered: false while staff have renewals off (RenewalSwitch): the app shows no box. An app from before it was sent
      # still shows one, so it starts unticked and says why ticking it changes nothing.
      def auto_renew
        offered = @page.offers_renewal?
        { label: PackageLinks::Page::AUTO_RENEW_LABEL, checked: @page.auto_renew_starts_on?, offered: offered,
          hint: offered ? @page.auto_renew_hint(told: PackageLinks::Page::TOLD_IN_APP) : PackageLinks::Page::RENEWAL_OFF_LINE }
      end

      # The "Promo code" row, in hicoach.app's words; nil unless a code can be typed here. The screen is read
      # again with ?promo_code= as the code is typed: code is then the code read, in capitals, and line what
      # it takes off; a code that can't be used has refusal instead, and the rest of buy is as without a code.
      def promo
        return unless @page.promo_row?

        { row: PackageLinks::Page::PROMO_ROW, unset: PackageLinks::Page::PROMO_UNSET, label: PackageLinks::Page::PROMO_ROW,
          hint: @page.promo_hint, max: @page.promo_max, code: @page.promo_code, line: @page.promo_line, refusal: @page.promo_refusal }
      end

      # What stops this login buying for now, with the page that fixes it (hicoach.app's, or HiCoach's
      # WhatsApp chat); nil when nothing does.
      def blocked
        if @page.stopped?
          { line: Copy.refusal("account_stopped"), button: WhatsappNumber::MESSAGE_HICOACH, web_url: WhatsappNumber.hicoach_url }
        elsif @page.paused? then { line: PackageLinks::Page::PAUSED_LINE, button: nil, web_url: nil }
        elsif @page.owes? then { line: PackageLinks::Page::OWES_LINE, button: CardPage::OWED_BUTTON, web_url: card_url }
        elsif @page.renewing? then { line: @page.renewing_line, button: nil, web_url: nil }
        elsif @page.card_missing? then { line: PackageLinks::Page::CARD_LINE, button: PackageLinks::Page::ADD_CARD_BUTTON, web_url: card_url }
        end
      end

      # hicoach.app's card page, which comes back to the link's page.
      def card_url = WebAddress.url(@page.card_page.delete_prefix("/"))
    end
  end
end
