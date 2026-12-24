module Payments
  # Asks Airwallex about the payments that wait for the student's bank, before a job decides what becomes of their
  # lesson or place. Airwallex says so in a message when the bank approved, and the app when the student comes back to
  # it; when neither reached HiCoach, nobody asked again, and a student who had approved in time lost their lesson, or
  # still owed for it (23 Dec 2026). What it answers is recorded as after a message (Sync).
  #
  # A payment of a login that isn't the payer any more is left alone while it is held: it would be taken for the payer's.
  # Taken, it is recorded as after a message, so that staff hear of it, and the payer's own lesson or place waits for none of it.
  class AskApprovals
    # How long nothing is decided on a guess: when Airwallex can't be asked, what is waiting is left as it is until this
    # long after it would have been cancelled, let go or called unpaid. Then the usual rule holds, whatever the reason
    # (PlaceHold.deadline). A class's place waits at least an hour before the 8 pm check that counts the paid places
    # (ClassHold::BEFORE_NIGHT_CHECK), so this must stay shorter than that.
    WAIT = 30.minutes

    # A lesson accepted or moved in its last day is past its deadline already: it waits from then, and is decided this
    # long before it starts, two runs of the job.
    BEFORE_START = 10.minutes

    # payments: CardPayments; those waiting for the bank are picked from them.
    def initialize(payments, now:)
      @now = now
      @unsure = {} # lesson or place => whether Airwallex couldn't be reached to ask (OutOfReach)
      payments.where(status: "needs_action").where.not(intent_id: nil).includes(:lesson, :group_class_place).find_each { ask(_1) }
    end

    # Whether the lesson or place is left as it is this time. since: when it would otherwise be decided.
    def wait?(subject, since:) = unsure?(subject) && @now < since + WAIT

    # Whether the student may have approved it without HiCoach knowing, and whether that is because Airwallex couldn't be
    # reached.
    def unsure?(subject) = @unsure.key?(subject)
    def out_of_reach?(subject) = @unsure.fetch(subject, false)

    # The same for a booked lesson that needs its hold. updated_at: when it was accepted or moved, at the earliest.
    def wait_for_hold?(lesson)
      waiting = lesson.card_payments.find_by(status: "needs_action") or return false
      wait?(lesson, since: [ PlaceHold.approve_by(lesson, waiting), lesson.updated_at ].max) && @now < lesson.starts_at - BEFORE_START
    end

    private

    def ask(payment)
      anothers = payment.subject.payer_id && payment.subject.payer_id != payment.payer_id
      return if anothers && Payments.gateway.intent(payment.intent_id).status != "SUCCEEDED"

      Sync.new(payment, now: @now).call
    rescue Unavailable => e
      @unsure[payment.subject] = e.is_a?(OutOfReach) unless anothers
      Rails.logger.warn("Payment #{payment.id} waiting for the bank not asked about: #{e.message}")
      KeepsFailures.not_done("Payment #{payment.id}", e)
    rescue StandardError => e
      @unsure[payment.subject] = false unless anothers
      Rails.error.report(e, handled: true, context: { approval_not_asked_about: "Payment #{payment.id}" })
    end
  end
end
