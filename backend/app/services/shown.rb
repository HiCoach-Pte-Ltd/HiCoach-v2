# A press does what its screen showed, or nothing. The API gives each answer a "shown", which the app sends back as it is
# with the press; a service compares it inside its lock with what the press would do now. An app that sends none is an
# older build, and nothing is compared for it.
module Shown
  CODE = "shown_changed".freeze

  def self.check!(sent, now, message)
    raise Requests::Refused.new(CODE, message) unless sent.nil? || sent == now
  end

  # The card the screen named ("Paying with Visa ending 4242"), as it named it. Having no card is the service's own refusal.
  def self.check_card!(sent, card)
    check!(sent, card.label, Copy.card_changed(card)) if card
  end
end
