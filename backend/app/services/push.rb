# Push notices to the phone app (slice 8, piece 3; plan docs/superpowers/plans/2026-12-13-slice-8-notifications.md).
# Notify.record hands each notice here; once it is saved for good, one PushJob a phone sends it
# through Push.current:
#   Push::Fcm       when FCM_PROJECT names the Firebase project: Firebase Cloud Messaging's HTTP v1 API,
#                   signed in as the server's own service account (no key file)
#   Push::Recorder  when it doesn't (development, and the test site until Joshua's step in
#                   docs/deploy/staging.md): sends nothing, and the try is recorded as "recorded only"
#   Push::Fake      in tests
#
# What a notice says and opens is Push::Words; a kind with no words there isn't pushed. A new chat
# message is pushed too (send_for_chat, one ChatPushJob a phone, words from Push::ChatWords), though it is
# no notice, and so is a reminder about things waiting on an answer (send_reminder, one ReminderPushJob a
# phone, words from Reminders::Words), and the student's lesson reminder and the coach's daily briefing
# (send_scheduled, one ScheduledPushJob a phone, words from Reminders::Coming and Reminders::Briefing).
# Every try is a PushMessage row. A push token is never put in a
# message, an answer or a log line.
module Push
  # What a push says, the app address it opens, whether it is an alarm and the Android notice channel
  # it shows in (Push::Words). chat: the conversation of a chat message's push (Push::ChatWords), so
  # the phone keeps one notice for each chat; nil on a notice's. notice: the id of a notice in the list of
  # notices (Push::Words), so a tap marks it read; nil on every other push. expires_at: when it stops being
  # useful (Recommended: Claude's choice, 23 Dec 2026): not sent from then on, and Firebase and Apple stop
  # keeping it for a phone that is off.
  Message = Data.define(:kind, :title, :body, :address, :alarm, :channel, :expires_at, :chat, :notice) do
    def initialize(chat: nil, notice: nil, **) = super
  end

  # How long a chat message's push waits before it goes: long enough for a chat open on the reader's
  # screen to hear of the message and mark it read (Chat::Live, then the screen's read), which
  # stops the push.
  CHAT_WAIT = 5.seconds

  # How long a push that asks for nothing by a set time, a chat message's too, is worth showing.
  USEFUL_FOR = 24.hours

  # What a sender says became of one push. expired: it stopped being useful before it went. gone: Firebase no longer knows the phone, so it is removed.
  # again: Firebase was busy or failing, so it is tried again later.
  Result = Data.define(:outcome, :answer, :gone, :again) do
    def self.sent(answer = nil) = new(outcome: "sent", answer: answer, gone: false, again: false)
    def self.expired = new(outcome: "expired", answer: nil, gone: false, again: false)
    def self.failed(answer, gone: false, again: false) = new(outcome: "failed", answer: answer, gone: gone, again: again)
  end

  # Firebase was busy or failing: PushJob tries again with a pause.
  class Busy < StandardError; end

  # Firebase refused a push for a reason that isn't the phone's: a missing role or Apple key, say. Reported.
  class Refused < StandardError; end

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

  # After the last try of a push of any kind: with Firebase down, or HiCoach's way in to it broken, nobody's phone rings,
  # and nobody at HiCoach would know. Told once while it lasts (Outage).
  def self.given_up(error)
    Outage.failed("firebase", error, what_it_means: "No phone is told of anything: Firebase doesn't answer. The notices are in the app")
  end

  # Whether the push of this notice reached one of the person's phones (slice 8, piece 11): Firebase took
  # it (outcome "sent") and that phone is still one of phones: it still says it allows notifications, on
  # a sign-in whose 30 days haven't run out. One phone is enough. "recorded only" (Push::Recorder: no
  # FCM_PROJECT, as on the test site) never left the server, so it doesn't count; nor does "failed", nor
  # a phone that has signed out since (its rows lose it).
  # seen_since: only a phone that has opened HiCoach since then counts (Emails::Cancelled).
  def self.reached?(notification, now: Time.current, seen_since: nil)
    PushMessage.where(notification_id: notification.id, user_id: notification.user_id, outcome: "sent",
                      push_device_id: phones(notification.user, now: now).where(last_seen_at: seen_since..).select(:id)).exists?
  end

  # Sends one notice to one phone and records the try (PushJob). Nothing goes to a phone that no longer
  # allows notifications or whose sign-in has run out. A phone Firebase no longer knows is removed;
  # its rows stay, without it. Raises Busy when Firebase should be tried again.
  def self.deliver(notification, device, now: Time.current)
    message = Words.for_phone(notification) or return
    return unless phones(notification.user, now: now).exists?(device.id)

    result = send_now(device, message, now)
    record(result, device, user_id: notification.user_id, notification: notification, message: message)
  rescue Busy
    raise
  rescue StandardError => e
    # Any other fault (the notice's words can't be written, the sender broke) leaves a "failed" row
    # too, with what went wrong, and the job still fails.
    record_fault(e, device, notification)
    raise
  end

  def self.record_fault(error, device, notification)
    PushMessage.create!(user_id: notification.user_id, push_device_id: device.id, notification: notification,
                        kind: notification.kind, title: "", body: "", address: "", alarm: false,
                        outcome: "failed", answer: "#{error.class}: #{error.message}".truncate(ANSWER_LIMIT))
  rescue StandardError => e
    Rails.logger.error("Push for notification #{notification.id}: the fault wasn't recorded: #{e.class}: #{e.message}")
  end

  # A new chat message (slice 8, piece 5b; spec, "Slice 8's choices"), queued after it is saved for
  # good, like a notice: to the other side of the chat, both sides for a staff message, never its
  # writer. It isn't a notice, so it is in no list of notices. A fault here never stops the message.
  def self.send_for_chat(message)
    ActiveRecord.after_all_transactions_commit { queue_chat(message) }
  rescue StandardError => e
    Rails.logger.error("Push for chat message #{message.id} not queued: #{e.class}: #{e.message}")
  end

  # The people a chat message is pushed to: whoever it is to on the other side, or both for staff.
  def self.chat_readers(message)
    conversation = message.conversation
    readers = case message.sent_by
    when "coach" then [ conversation.person ]
    when "student" then [ conversation.coach_profile.user ]
    else [ conversation.coach_profile.user, conversation.person ]
    end
    readers.reject { _1.id == message.sender_id }
  end

  def self.queue_chat(message)
    jobs = chat_readers(message).flat_map do |reader|
      phones(reader).pluck(:id).map { ChatPushJob.new(message.id, reader.id, _1).set(wait: CHAT_WAIT) }
    end
    ActiveJob.perform_all_later(jobs) if jobs.any?
  rescue StandardError => e
    Rails.logger.error("Push for chat message #{message.id} not queued: #{e.class}: #{e.message}")
  end
  private_class_method :queue_chat

  # Sends one chat message to one of reader's phones and records the try (ChatPushJob), as deliver
  # does for a notice. Nothing goes once reader has read the chat since the message came: the chat
  # was open on one of their screens (spec: no push while that chat is open on screen). Nor does
  # anything go to the person while the coach's account is switched off: the chat is hidden from them
  # then (Chat::StudentChat.coach), so the tap would open nothing. Both are read when the push goes,
  # since either can change while it waits.
  def self.deliver_chat(chat_message, reader, device, now: Time.current)
    conversation = Conversation.find(chat_message.conversation_id)
    return if read_since?(conversation, chat_message, reader)
    return if reader.id == conversation.person_id && coach_off?(conversation)

    message = ChatWords.for(chat_message, reader) or return
    return unless phones(reader, now: now).exists?(device.id)

    result = send_now(device, message, now)
    record(result, device, user_id: reader.id, message: message, chat_message: chat_message)
  end

  # A reminder about things waiting on an answer (Reminders::Run, slice 8, piece 6): one ReminderPushJob
  # a phone, with the things as [kind, record id] pairs; the job writes the words again when it sends, as
  # PushJob does, so no name sits in the job queue. Queued at once: the run has already claimed them.
  def self.send_reminder(user, things)
    about = things.map { [ _1.kind, _1.record_id ] }
    jobs = phones(user).pluck(:id).map { ReminderPushJob.new(user.id, _1, about) }
    ActiveJob.perform_all_later(jobs) if jobs.any?
  rescue StandardError => e
    Rails.logger.error("Reminder push for user #{user.id} not queued: #{e.class}: #{e.message}")
  end

  # The student's lesson reminder or the coach's daily briefing (Reminders::Coming, Reminders::Briefing,
  # slice 8, piece 7), already claimed by the run: one ScheduledPushJob a phone, with ids only (the
  # person, the phone, the reminders row's kind and record id). The job writes the words when it sends.
  def self.send_scheduled(user, kind, record_id)
    jobs = phones(user).pluck(:id).map { ScheduledPushJob.new(user.id, _1, kind, record_id) }
    ActiveJob.perform_all_later(jobs) if jobs.any?
  rescue StandardError => e
    Rails.logger.error("Scheduled push for user #{user.id} not queued: #{e.class}: #{e.message}")
  end

  # Sends one reminder, lesson reminder or briefing to one phone and records the try (ReminderPushJob,
  # ScheduledPushJob), with the phones rule of deliver.
  def self.deliver_reminder(user, device, message, now: Time.current)
    return unless phones(user, now: now).exists?(device.id)

    result = send_now(device, message, now)
    record(result, device, user_id: user.id, message: message)
  end

  # Whether reader has had the chat open since the message came. Their side's read mark is set when
  # an open chat shows the message (and when they write in it).
  def self.read_since?(conversation, chat_message, reader)
    read_at = reader.id == conversation.person_id ? conversation.person_read_at : conversation.coach_read_at
    read_at.present? && read_at >= chat_message.created_at
  end

  # The student chat's rule (Identity::Access.chats_hidden: the coach's account is switched off),
  # read from the database now and past the query cache: the job may hold a coach loaded before the
  # switch. A coach who closed their own account leaves the chat to be read, so a message HiCoach's
  # staff write in it still reaches the student's phone.
  # A switched-off person needs no such check: switching off ends their sign-ins, and with them their
  # phones, and the coach can still open the chat.
  def self.coach_off?(conversation)
    User.uncached { Identity::Access.chats_hidden.exists?(id: conversation.coach_profile.user_id) }
  end

  # Late jobs and tries again too: a push whose time has passed isn't sent, and its row says "expired".
  def self.send_now(device, message, now)
    message.expires_at <= now ? Result.expired : current.deliver(device, message)
  end

  # The try's row in the push log. A chat message's row keeps no words of the message. A refusal that
  # isn't about the phone is reported: it isn't tried again, and nobody at HiCoach would know that
  # phones stay silent.
  def self.record(result, device, user_id:, message:, notification: nil, chat_message: nil)
    PushMessage.create!(user_id: user_id, push_device: device, notification: notification, message: chat_message,
                        kind: message.kind, title: message.title, body: chat_message ? "" : message.body,
                        address: message.address, alarm: message.alarm, outcome: result.outcome,
                        answer: result.answer&.truncate(ANSWER_LIMIT))
    device.delete if result.gone
    if result.outcome == "failed" && !result.gone && !result.again
      Rails.error.report(Refused.new("Firebase answered #{result.answer&.truncate(100)}"), handled: true, context: { push_kind: message.kind })
    end
    raise Busy, "Firebase answered #{result.answer&.truncate(100)}" if result.again

    return unless result.outcome == "sent"

    Outage.over("firebase")
    GroupClasses::GivePlaces.notice_reached(notification) if notification
  end
  private_class_method :chat_readers, :read_since?, :coach_off?, :send_now, :record, :record_fault
end
