module ApplicationHelper
  # Words for a page's script, inside double quotes: "<%= script_text(Copy.refusal("x")) %>". `j` alone
  # gives a plain string, so ERB then HTML-escapes it and an apostrophe reaches the person as "&#39;".
  # escape_javascript already makes the text safe in a script (quotes, new lines and "</" escaped).
  def script_text(text) = escape_javascript(text).html_safe

  # The ways to pay in Airwallex's form, for the scripts that open it: a card, and Apple Pay above it once it
  # is on (Payments.apple_pay?). Airwallex's form shows Apple Pay only on a device that has it. Apple's sheet is
  # told the countries HiCoach takes cards from; the server checks the card again either way.
  # buttonType: left out, the button reads "Subscribe with Apple Pay" when a card is saved for later lessons, and
  # nobody subscribes to anything (Joshua, 23 Dec 2026: "pay with apple pay").
  # saving: nothing is taken now, so the sheet shows the amount as pending and not as S$0.
  def pay_form_methods(saving: false)
    return 'methods: ["card"]'.html_safe unless Payments.apple_pay?

    sheet = { countryCode: Payments::DOMESTIC, supportedCountries: Payments.card_countries, totalPriceLabel: "HiCoach",
              totalPriceType: saving ? "pending" : "final", buttonType: "pay" }
    "methods: [\"applepay\", \"card\"], applePayRequestOptions: #{json_escape(sheet.to_json)}".html_safe
  end
end
