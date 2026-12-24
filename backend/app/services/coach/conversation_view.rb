module Coach
  # The chat screen for one of the coach's conversations: who it is with, and a page of 30 messages,
  # the oldest first. `earlier` is the id to send as `before` for the page before it, or nil at the
  # start of the chat. "Seen" sits under the coach's last message once the other person has read it
  # (spec, "Chat, 8 Dec 2026").
  class ConversationView
    PER_PAGE = 30

    # One message as the coach's app shows it. A staff message is from "HiCoach"; who wrote it stays
    # on the server.
    # `card` is nil for a plain message (Chat::Cards).
    def self.message_json(message, conversation, now:, seen: false)
      { id: message.id, text: message.body, parts: Chat::Links.json(message), sent_by: message.sent_by, mine: message.sent_by == "coach",
        from: (Message::STAFF_NAME if message.sent_by == "staff"), sent_at: message.created_at.in_time_zone.iso8601,
        time: Copy.time(message.created_at), day: Chat::Labels.day(message.created_at, now), seen: seen,
        card: Chat::Cards.json(message, conversation, viewer: "coach", now: now) }
    end

    def initialize(coach_profile, conversation, before: nil, now: Time.current)
      @coach = coach_profile
      @conversation = conversation
      @before = before
      @now = now
    end

    def call
      # One message more than a page, to know whether there are earlier ones.
      found = page.includes(lesson_link: %i[lesson recurring_series]).order(created_at: :desc, id: :desc).limit(PER_PAGE + 1).to_a
      shown = found.first(PER_PAGE).reverse
      seen = seen_message_id
      { conversation: header,
        messages: shown.map { self.class.message_json(_1, @conversation, now: @now, seen: _1.id == seen) },
        earlier: (shown.first.id if found.size > PER_PAGE) }
    end

    private

    # A person who closed their own account leaves the chat for the coach to read, and nobody can
    # write in it (Identity::Access.check_chat!), as a closed coach's chat is for their student
    # (Chat::StudentView). It reads as blocked "by_them", with its own line in place of the box to
    # write in (blocked_line, nil for a block: the app has those words), no WhatsApp link, and nobody
    # to block (can_block). While the person blocks the coach there is no WhatsApp link either (question P29).
    def header
      person = @conversation.person
      closed = Identity::Access.closed?(person)
      reachable = !closed && @conversation.blocked_by_person_at.nil?
      { id: @conversation.id, person_id: person.id, name: person.name, line: Chat::People.new(@coach).line(person.id),
        whatsapp_url: (WhatsappNumber.chat_url(person.whatsapp_number) if person.whatsapp_number && reachable),
        blocked: closed ? "by_them" : @conversation.blocked_for("coach"),
        blocked_line: (Copy.sentences("#{Copy.first_name(person.name)} is no longer on HiCoach. You can still read this chat, but no new messages can be sent.") if closed),
        can_block: !closed,
        unread: Chat::Unread.for_coach(@coach, conversation_ids: [ @conversation.id ]).fetch(@conversation.id, 0) }
    end

    # The messages before the one whose id is `before`; the latest when it isn't given (or isn't a
    # message of this chat).
    def page
      anchor = @before.present? && @conversation.messages.find_by(id: @before)
      return @conversation.messages unless anchor

      @conversation.messages.where("(messages.created_at, messages.id) < (?, ?)", anchor.created_at, anchor.id)
    end

    # The coach's last message, if the other person has read it.
    def seen_message_id
      read_at = @conversation.person_read_at
      return nil unless read_at

      last_id, sent_at = @conversation.messages.where(sent_by: "coach").order(created_at: :desc, id: :desc).pick(:id, :created_at)
      last_id if sent_at && sent_at <= read_at
    end
  end
end
