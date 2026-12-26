module Chat
  # Puts a message into a conversation (spec, "Chat, 8 Dec 2026"). as: whose message it is, "coach",
  # "student" or "staff"; sender: the login that wrote it (for staff, the staff member, which only
  # the server keeps). Refuses an empty message and one over 2,000 characters (invalid_message).
  #
  # The response-time clock: a student's message starts it unless it is already running; the coach's
  # next message stops it and keeps the time on that message. A staff message neither starts nor
  # stops it.
  #
  # The screens that have the chat open are told once the message is saved (Chat::Live), and the other
  # side's phones are pushed it (Push.send_for_chat).
  #
  # card: makes the message a card ("lesson", with its lesson_link, or "booking_page"); text is then
  # the line the chat list shows for it. In a blocked chat only staff can post (chat_blocked), and
  # the same when the account on the other side is switched off (Identity::Access.check_chat!).
  #
  # id: the id the message is to have, chosen by the form it was written in: sent twice, it is one message,
  # and the other side's phones ring once. Other words from the same form (the browser's Back) are another message.
  class Post
    def initialize(conversation, sender:, as:, text:, now: Time.current, card: nil, lesson_link: nil, id: nil)
      @conversation = conversation
      @sender = sender
      @as = as
      @text = text
      @now = now
      @card = card
      @lesson_link = lesson_link
      @id = id
    end

    def call
      body = @text.to_s.delete("\u0000").gsub("\r\n", "\n").strip
      refuse("message_empty") if body.empty?
      refuse("message_too_long") if body.length > Message::MAX_LENGTH
      # Not a card, whose words are HiCoach's own, nor staff.
      BlockedWords.check!("#{body}\n#{Links.read(body)}", code: "invalid_message") unless @card || @as == "staff"

      sent = nil
      message = @conversation.with_lock do
        next if @id && (sent = @conversation.messages.find_by(id: @id, body: body))

        Blocks.check!(@conversation, @as) unless @as == "staff"
        Identity::Access.check_chat!(@conversation, @as)
        waiting = @conversation.waiting_since
        answered = @as == "coach" && waiting
        message = @conversation.messages.create!(
          id: (@id unless @id && Message.exists?(id: @id)), sent_by: @as, sender: @sender, body: body, created_at: @now, card: @card, lesson_link: @lesson_link,
          reply_seconds: (AwakeTime.seconds(waiting, @now) if answered)
        )
        @conversation.update!(last_message_at: @now, waiting_since: waiting_after(waiting), **read_mark)
        message
      end
      return sent if sent

      Live.message(@conversation, message)
      Push.send_for_chat(message)
      message
    end

    private

    # Whoever writes has read everything before it.
    def read_mark
      case @as
      when "coach" then { coach_read_at: @now }
      when "student" then { person_read_at: @now }
      else {}
      end
    end

    def waiting_after(waiting)
      case @as
      when "coach" then nil
      when "student" then waiting || @now
      else waiting
      end
    end

    def refuse(code)
      raise ::Requests::Refused.new("invalid_message", Copy.refusal(code))
    end
  end
end
