module Payments
  # Permissions to charge a login's card that Airwallex has and HiCoach doesn't know of: the card passed
  # its check in Airwallex's form, and the answer never reached HiCoach (the app closed, no signal), so
  # Payments::SaveCard never kept it. HiCoach can't charge such a card, and the person would add it twice.
  #
  # Nothing is ever charged here: a card found is only kept, as if its form had just finished.
  class LostPermissions
    # A permission younger than this may still be on its way to SaveCard: a bank's page can stay open for longer
    # than the hour a card form is good for. Waiting costs nothing, as HiCoach never charges one it doesn't know.
    ENDED_AFTER = 1.day
    # Statuses in which Airwallex may not charge: ended already, or the person never finished.
    NO_PERMISSION = %w[DISABLED REQUIRES_PAYMENT_METHOD REQUIRES_CUSTOMER_ACTION].freeze

    def initialize(user, now:)
      @user = user
      @now = now
    end

    # With no card saved, the newest permission that came from HiCoach's own card step becomes the login's card
    # (SaveCard, with all its checks). Every other one HiCoach doesn't know is ended, once it is a day
    # old. Returns the PaymentCard found, or nil. Raises Unavailable.
    def find_card
      return if @user.airwallex_customer_id.blank?

      card = nil
      unknown.each do |permission|
        card ||= keep(permission) unless @user.payment_cards.active.exists?
        end_one(permission) if permission.created_at && permission.created_at < @now - ENDED_AFTER
      end
      card
    end

    # For a closed account: every permission this customer still has at Airwallex is ended, known here or not.
    # Raises Unavailable, and the hourly run tries again.
    def end_all
      return if @user.airwallex_customer_id.blank?

      gateway = Payments.gateway or raise Unavailable, "payments are off"
      permitted.each { gateway.disable_consent(_1.id) }
      @user.update_columns(card_permissions_ended_at: @now)
    end

    # The closed accounts Airwallex is still to be asked about. Asked again once a form that was open at the
    # closing can no longer be finished.
    def self.left(closed)
      closed.where.not(airwallex_customer_id: nil)
            .where("card_permissions_ended_at IS NULL OR card_permissions_ended_at < closed_at + INTERVAL '2 hours'")
    end

    private

    # Only this customer's, whatever Airwallex's list holds: ending someone else's would lose them their card.
    def permitted
      Payments.gateway.consents(@user.airwallex_customer_id)
              .select { _1.customer_id == @user.airwallex_customer_id && NO_PERMISSION.exclude?(_1.status) }
    end

    # Newest first.
    def unknown
      open = permitted
      known = PaymentCard.where(consent_id: open.map(&:id)).pluck(:consent_id)
      open.reject { known.include?(_1.id) }.sort_by { _1.created_at || Time.zone.at(0) }.reverse
    end

    def keep(permission)
      return unless from_card_step?(permission)

      SaveCard.new(@user, intent_id: permission.first_intent_id, now: @now, only_first: true).call
    rescue Requests::Refused
      # Not a card HiCoach takes (SaveCard says why).
      nil
    end

    # The payment it was approved with was for nothing, as only the card step's is (Airwallex#card_setup), and
    # names this permission back.
    def from_card_step?(permission)
      return false if permission.first_intent_id.blank?

      intent = Payments.gateway.intent(permission.first_intent_id)
      intent.amount_cents.zero? && intent.customer_id == @user.airwallex_customer_id && intent.consent_id == permission.id
    rescue Unavailable => e
      raise unless e.status == 404

      false
    end

    # Unless it was kept meanwhile.
    def end_one(permission)
      Payments.gateway.disable_consent(permission.id) unless PaymentCard.exists?(consent_id: permission.id)
    end
  end
end
