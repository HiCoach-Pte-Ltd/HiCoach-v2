# Push notices to the phone app (slice 8, piece 3; plan docs/superpowers/plans/2026-12-13-slice-8-notifications.md).
# Notify.record hands each notice here; once it is saved for good, one PushJob a phone sends it
# through Push.current:
#   Push::Fcm       when FCM_PROJECT names the Firebase project: Firebase Cloud Messaging's HTTP v1 API,
#                   signed in as the server's own service account (no key file)
#   Push::Recorder  when it doesn't (development, and the test site until Joshua's step in
#                   docs/deploy/staging.md): sends nothing, and the try is recorded as "recorded only"
#   Push::Fake      in tests
#
# What a notice says and opens is Push::Words; a kind with no words there isn't pushed. Every try is a
# PushMessage row. A push token is never put in a message, an answer or a log line.
module Push
  # What a push says, the app address it opens, whether it is an alarm and the Android notice channel
  # it shows in (Push::Words).
  Message = Data.define(:kind, :title, :body, :address, :alarm, :channel)

  # What a sender says became of one push. gone: Firebase no longer knows the phone, so it is removed.
  # again: Firebase was busy or failing, so it is tried again later.
  Result = Data.define(:outcome, :answer, :gone, :again) do
    def self.sent(answer = nil) = new(outcome: "sent", answer: answer, gone: false, again: false)
    def self.failed(answer, gone: false, again: false) = new(outcome: "failed", answer: answer, gone: gone, again: again)
  end

  # Firebase was busy or failing: PushJob tries again with a pause.
  class Busy < StandardError; end

  # Firebase's answer is kept this long at most.
  ANSWER_LIMIT = 500

  def self.current
    return @current if defined?(@current)

    @current = build
  end

  class << self
    attr_writer :current
  end

  def self.build
    project = ENV["FCM_PROJECT"].presence
    return Fcm.new(project: project) if project

    Rails.env.test? ? Fake.new : Recorder.new
  end

  # The phones a push to this person goes to now: those that allow notifications, on a sign-in whose
  # 30 days haven't run out. The daily sweep that deletes ended sign-ins (AllowlistedJwt.sweep) can be
  # up to a day late, so the time is checked here too.
  def self.phones(user, now: Time.current)
    PushDevice.where(user_id: user.id, allows_notifications: true).joins(:allowlisted_jwt).where("allowlisted_jwts.exp > ?", now)
  end

  # Queues the push of a notice that has just been recorded, after it is saved for good: nothing goes
  # for a notice whose transaction rolls back. A fault here never stops what recorded the notice.
  def self.send_for(notification)
    return unless Words.pushed?(notification.kind)

    ActiveRecord.after_all_transactions_commit { queue(notification) }
  rescue StandardError => e
    Rails.logger.error("Push for notification #{notification.id} not queued: #{e.class}: #{e.message}")
  end

  def self.queue(notification)
    jobs = phones(notification.user).pluck(:id).map { PushJob.new(notification.id, _1) }
    ActiveJob.perform_all_later(jobs) if jobs.any?
  rescue StandardError => e
    Rails.logger.error("Push for notification #{notification.id} not queued: #{e.class}: #{e.message}")
  end
  private_class_method :queue

  # Sends one notice to one phone and records the try (PushJob). Nothing goes to a phone that no longer
  # allows notifications or whose sign-in has run out. A phone Firebase no longer knows is removed;
  # its rows stay, without it. Raises Busy when Firebase should be tried again.
  def self.deliver(notification, device, now: Time.current)
    message = Words.for(notification) or return
    return unless phones(notification.user, now: now).exists?(device.id)

    result = current.deliver(device, message)
    PushMessage.create!(user_id: notification.user_id, push_device: device, notification: notification, kind: message.kind,
                        title: message.title, body: message.body, address: message.address, alarm: message.alarm,
                        outcome: result.outcome, answer: result.answer&.truncate(ANSWER_LIMIT))
    device.delete if result.gone
    raise Busy, "Firebase answered #{result.answer&.truncate(100)}" if result.again
  end
end
