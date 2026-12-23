module Payments
  # Asks Airwallex about the payments that wait for the student's bank, before a job decides what becomes of their
  # lesson or place. Airwallex says so in a message when the bank approved, and the app when the student comes back to
  # it; when neither reached HiCoach, nobody asked again, and a student who had approved in time lost their lesson, or
  # still owed for it (23 Dec 2026). What it answers is recorded as after a message (Sync).
  #
  # A payment of a login that isn't the payer any more is left alone: held, it would be taken for the payer's.
  class AskApprovals
    # How long nothing is decided on a guess: when Airwallex can't be asked, what is waiting is left as it is until this
    # long after it would have been cancelled, let go or called unpaid. Then the usual rule holds, whatever the reason
    # (PlaceHold.deadline). A class's place waits at least an hour before the 8 pm check that counts the paid places
    # (ClassHold::BEFORE_NIGHT_CHECK), so this must stay shorter than that.
    WAIT = 30.minutes

    # payments: CardPayments; those waiting for the bank are picked from them.
    def initialize(payments, now:)
      @now = now
      @unsure = []
      payments.where(status: "needs_action").where.not(intent_id: nil).includes(:lesson, :group_class_place).find_each { ask(_1) }
    end

    # Whether the lesson or place is left as it is this time. since: when it would otherwise be decided.
    def wait?(subject, since:) = @unsure.include?(subject) && @now < since + WAIT

    private

    def ask(payment)
      return if payment.subject.payer_id && payment.subject.payer_id != payment.payer_id

      Sync.new(payment, now: @now).call
    rescue Unavailable => e
      @unsure << payment.subject
      Rails.logger.warn("Payment #{payment.id} waiting for the bank not asked about: #{e.message}")
    rescue StandardError => e
      @unsure << payment.subject
      Rails.error.report(e, handled: true, context: { approval_not_asked_about: "Payment #{payment.id}" })
    end
  end
end
