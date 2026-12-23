module Payments
  # The last step of saving a card: the browser says Airwallex's card form finished, and HiCoach
  # asks Airwallex itself what happened, never trusting the browser. The card is kept only if the
  # set-up belongs to this login and the card passed its check (3-D Secure included) with permission
  # for HiCoach to charge it later. A card saved before is replaced, and its permission is ended.
  #
  # Only a card issued in Singapore is kept (decided 9 Dec 2026; Payments.card_allowed?). Any other,
  # or one whose country Airwallex doesn't give, is refused: its permission is ended at once and the
  # card saved before stays.
  class SaveCard
    # only_first: the card is kept only while the login has none (LostPermissions).
    def initialize(user, intent_id:, now:, only_first: false)
      @user = user
      @intent_id = intent_id.to_s
      @now = now
      @only_first = only_first
    end

    # Returns the PaymentCard. Raises Requests::Refused (card_not_saved, card_not_singapore) or
    # Payments::Unavailable.
    def call
      consent, country = checked_consent
      old = []
      card = @user.with_lock do
        existing = PaymentCard.find_by(consent_id: consent.id)
        refuse unless existing.nil? || existing.user_id == @user.id
        next existing if existing

        old = @user.payment_cards.active.to_a
        refuse if @only_first && old.any?

        old.each { _1.update!(status: "replaced", replaced_at: @now) }
        @user.payment_cards.create!(consent_id: consent.id, payment_method_id: consent.payment_method_id, brand: consent.brand,
                                    last4: consent.last4, expiry_month: consent.expiry_month, expiry_year: consent.expiry_year,
                                    issuer_country: country, wallet: consent.wallet)
      end
      old.each { end_permission(_1) }
      card
    end

    private

    def checked_consent
      mine = @user.airwallex_customer_id
      refuse if mine.blank? || @intent_id.blank?
      intent = Payments.gateway.intent(@intent_id)
      refuse unless intent.customer_id == mine && intent.consent_id.present?

      consent = Payments.gateway.consent(intent.consent_id)
      refuse unless consent.customer_id == mine && consent.status == "VERIFIED" && consent.next_triggered_by == "merchant"
      refuse unless consent.last4.to_s.match?(/\A\d{4}\z/) && (1..12).cover?(consent.expiry_month)

      country = consent.issuer_country || intent.issuer_country
      not_singapore(consent) unless Payments.card_allowed?(country)
      [ consent, country ]
    end

    # A card saved now that this login already has is left alone; any other is given up at Airwallex.
    def not_singapore(consent)
      end_permission(consent) unless PaymentCard.exists?(consent_id: consent.id)
      raise Requests::Refused.new("card_not_singapore", Copy.refusal("card_not_singapore"))
    end

    # The old card can't be charged by HiCoach any more. If Airwallex can't be reached the new card
    # still stands; the old permission is simply never used.
    def end_permission(card)
      Payments.gateway.disable_consent(card.is_a?(PaymentCard) ? card.consent_id : card.id)
    rescue Unavailable => e
      Rails.logger.warn("Could not end the permission on a replaced card: #{e.message}")
    end

    def refuse
      raise Requests::Refused.new("card_not_saved", Copy.refusal("card_not_saved"))
    end
  end
end
