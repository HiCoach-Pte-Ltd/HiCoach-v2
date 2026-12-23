module Push
  # What a new chat message says on the phone of one person in the chat (slice 8, piece 5b; spec, "Slice
  # 8's choices": the sender's name and the start of the message). A chat message is no notice, so this is
  # apart from Push::Words, which has the words of notices.
  #
  #   title    who wrote it, as the chat shows them to this reader: the person's name to the coach, the
  #            coach's to the person, "HiCoach" for a staff message
  #   body     the start of the message, cut at a word near BODY_LENGTH characters; a card's is the line
  #            the chat list shows for it ("Lesson: Sat 19 Dec, 9:00 am", "Booking page")
  #   address  the chat, on this reader's side: the coach's by the chat's id, the person's by the coach's
  #            booking page address (mobile/lib/app/router.dart)
  #   chat     the conversation's id: the phone keeps one notice for each chat, the newest (Push::Fcm)
  module ChatWords
    KIND = "chat_message".freeze
    BODY_LENGTH = 100

    # The Message for reader, the coach or the person of the message's chat; nil for anyone else.
    def self.for(message, reader)
      conversation = message.conversation
      coach = conversation.coach_profile
      side = if reader.id == coach.user_id then :coach
      elsif reader.id == conversation.person_id then :student
      end
      return unless side

      address = side == :coach ? "/messages/chat/#{conversation.id}" : "/my/chat/#{coach.slug}"
      Message.new(kind: KIND, title: title(message, side), body: body(message), address: address, alarm: false,
                  channel: "messages", expires_at: message.created_at + USEFUL_FOR, chat: conversation.id)
    end

    def self.title(message, side)
      return ::Message::STAFF_NAME if message.sent_by == "staff"

      side == :coach ? message.conversation.person.name : message.conversation.coach_profile.user.name
    end

    def self.body(message) = message.body.squish.truncate(BODY_LENGTH, separator: " ", omission: "…")

    private_class_method :title, :body
  end
end
