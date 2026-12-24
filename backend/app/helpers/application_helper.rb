module ApplicationHelper
  # Words for a page's script, inside double quotes: "<%= script_text(Copy.refusal("x")) %>". `j` alone
  # gives a plain string, so ERB then HTML-escapes it and an apostrophe reaches the person as "&#39;".
  # escape_javascript already makes the text safe in a script (quotes, new lines and "</" escaped).
  def script_text(text) = escape_javascript(text).html_safe

  # The ways to pay in Airwallex's form, for the scripts that open it: a card, and above it Apple Pay and Google
  # Pay once each is on (Payments.apple_pay?, google_pay?). Airwallex's form shows each only on a device that has
  # it. Their sheets are told the countries HiCoach takes cards from; the server checks the card again either way.
  # buttonType: left out, the button reads "Subscribe with Apple Pay" when a card is saved for later lessons, and
  # nobody subscribes to anything (Joshua, 23 Dec 2026: "pay with apple pay"). Google Pay's says the same.
  # saving: nothing is taken now, so the sheet shows the amount as pending and not as S$0.
  def pay_form_methods(saving: false)
    methods = [ "card" ]
    sheets = {}
    if Payments.google_pay?
      methods.unshift("googlepay")
      # allowedIssuerCountryCodes is Google's own name for the rule. Airwallex's list of these options leaves it out
      # (https://www.airwallex.com/docs/js/payments/dropin/), so only the server's check is sure to hold.
      sheets[:googlePayRequestOptions] = { countryCode: Payments::DOMESTIC, allowedIssuerCountryCodes: Payments.card_countries,
                                           merchantInfo: { merchantName: "HiCoach" },
                                           totalPriceStatus: saving ? "NOT_CURRENTLY_KNOWN" : "FINAL", buttonType: "pay" }
    end
    if Payments.apple_pay?
      methods.unshift("applepay")
      sheets[:applePayRequestOptions] = { countryCode: Payments::DOMESTIC, supportedCountries: Payments.card_countries,
                                          totalPriceLabel: "HiCoach", totalPriceType: saving ? "pending" : "final", buttonType: "pay" }
    end
    [ "methods: #{methods.inspect}", *sheets.map { |name, sheet| "#{name}: #{json_escape(sheet.to_json)}" } ].join(", ").html_safe
  end

  # A sentence with an email address in it, which at large text breaks after the "@" or a dot in the name before it,
  # not before its last letter ("hello@hicoach.ap|p").
  def break_addresses(text) = h(text).gsub(/\S+@/) { _1.gsub(/[.@]/) { |mark| "#{mark}<wbr>" } }.html_safe

  # A chat message's words with its links (Chat::Links.json). Another site opens in a new tab once the person
  # says so (web/chats/show's script), and is told nothing about where they came from.
  def message_with_links(parts)
    safe_join(parts.map do |part|
      next part[:text] unless part[:link]
      next link_to(part[:text], part[:text], class: "web-msg-link") if Chat::Links.own?(part[:text])

      link_to(part[:text], part[:text], class: "web-msg-link", target: "_blank", rel: "noopener noreferrer nofollow", data: { asks: true })
    end)
  end
end
