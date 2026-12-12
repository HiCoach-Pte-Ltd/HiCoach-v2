module Student
  module App
    # The student app's Messages tab (spec, "Chat, 8 Dec 2026"): the person's chats with their coaches, the
    # latest first, each with its last message as the coach's list labels it, from the person's side, and
    # how many they haven't read; and the total, for the tab's number. A chat nobody has written in yet
    # isn't listed, and neither is one whose coach's account is switched off: hicoach.app doesn't find
    # that coach's chat page either.
    class ChatList
      # What hicoach.app's Messages tab says with no chat yet, and how one starts.
      NONE_TITLE = "No messages yet".freeze
      NONE_LINE = "To write to a coach, choose Message on their card on Home or on one of your lessons.".freeze

      # The coach as the chat screens show them.
      def self.coach(coach)
        name = coach.user.name
        { id: coach.id, slug: coach.slug, name: name, first_name: Copy.first_name(name), photo_url: coach.photo_link }
      end

      def initialize(person, now:)
        @person = person
        @now = now
      end

      # shortcut: every chat in one answer, no pages; page it as Coach::ConversationList does if a person
      # ever has more than a few dozen coaches.
      def call
        chats = Conversation.where(person: @person).where.not(last_message_at: nil).coach_on.includes(coach_profile: :user)
                            .order(last_message_at: :desc, id: :desc).to_a
        last = Coach::ConversationList.last_messages(chats)
        unread = Chat::Unread.for_person(@person)
        { chats: chats.map { entry(_1, last.fetch(_1.id), unread.fetch(_1.id, 0)) }, unread: unread.values.sum }
      end

      private

      def entry(conversation, message, unread)
        text = message.body.squish.truncate(Coach::ConversationList::PREVIEW_LENGTH)
        { id: conversation.id, coach: self.class.coach(conversation.coach_profile), unread: unread,
          last_message: { text: text, sent_by: message.sent_by, when: Chat::Labels.short(message.created_at, @now),
                          preview: preview(message.sent_by, text) } }
      end

      # The person's own message starts "You:", HiCoach's "HiCoach:", as in the coach's list.
      def preview(sent_by, text)
        case sent_by
        when "student" then "You: #{text}"
        when "staff" then "#{Message::STAFF_NAME}: #{text}"
        else text
        end
      end
    end
  end
end
