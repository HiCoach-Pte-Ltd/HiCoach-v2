module Payments
  # The first step of saving a card: the login gets its Airwallex customer (once), and a zero-amount
  # payment is opened for Airwallex's card form to complete. Nothing is taken from the card.
  class StartCard
    def initialize(user)
      @user = user
    end

    # What the card form in the browser needs. Raises Payments::Unavailable.
    def call
      setup = Payments.gateway.card_setup(customer_id)
      { intent_id: setup.intent_id, client_secret: setup.client_secret, currency: CURRENCY, env: Payments.gateway.env }
    end

    private

    def customer_id
      @user.with_lock do
        @user.update!(airwallex_customer_id: Payments.gateway.create_customer(@user)) if @user.airwallex_customer_id.blank?
        @user.airwallex_customer_id
      end
    end
  end
end
