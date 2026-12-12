module Coach
  # The Messages tab: the coach's chats, the latest first, a page of 30 at a time, each with its last
  # message and how many messages the coach hasn't read; and the total unread, for the tab's number.
  # A chat nobody has written in yet isn't listed.
  class ConversationList
    PER_PAGE = 30
    PREVIEW_LENGTH = 140

    def initialize(coach_profile, page: 1, now: Time.current)
      @coach = coach_profile
      @page = [ page.to_i, 1 ].max
      @now = now
    end

    def call
      # One chat more than a page, to know whether there is a next page.
      found = @coach.conversations.where.not(last_message_at: nil).includes(:person)
                    .order(last_message_at: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      shown = found.first(PER_PAGE)
      last = self.class.last_messages(shown)
      unread = Chat::Unread.for_coach(@coach, conversation_ids: shown.map(&:id))
      people = Chat::People.new(@coach)
      { conversations: shown.map { entry(_1, last[_1.id], unread.fetch(_1.id, 0), people) },
        next_page: (@page + 1 if found.size > PER_PAGE), unread: Chat::Unread.total_for_coach(@coach) }
    end

    # { conversation id => its latest message }
    def self.last_messages(conversations)
      Message.where(conversation_id: conversations.map(&:id)).select("DISTINCT ON (messages.conversation_id) messages.*")
             .order(:conversation_id, created_at: :desc, id: :desc).index_by(&:conversation_id)
    end

    private

    def entry(conversation, message, unread, people)
      { id: conversation.id, name: conversation.person.name, line: people.line(conversation.person_id), unread: unread,
        last_message: { text: message.body.squish.truncate(PREVIEW_LENGTH), sent_by: message.sent_by,
                        when: Chat::Labels.short(message.created_at, @now) } }
    end
  end
end
