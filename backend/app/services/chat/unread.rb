module Chat
  # Messages a coach hasn't read: the student's and HiCoach's messages since the coach last had the
  # chat open (or sent a message in it).
  module Unread
    # { conversation id => count }, only for conversations with unread messages.
    def self.for_coach(coach_profile, conversation_ids: nil)
      scope = Message.joins(:conversation).where(conversations: { coach_profile_id: coach_profile.id }).where.not(sent_by: "coach")
                     .where("conversations.coach_read_at IS NULL OR messages.created_at > conversations.coach_read_at")
      scope = scope.where(conversation_id: conversation_ids) if conversation_ids
      scope.group(:conversation_id).count
    end

    # The number on the Messages tab.
    def self.total_for_coach(coach_profile) = for_coach(coach_profile).values.sum

    # Messages the person in a chat hasn't read: the coach's and HiCoach's since they last had the chat
    # open (or sent a message in it). { conversation id => count }, only for conversations with unread
    # messages. A chat with a coach whose account is switched off is left out, as the chat itself is
    # (Chat::StudentChat.coach).
    def self.for_person(person, conversation_ids: nil)
      scope = Message.joins(:conversation).merge(Conversation.where(person_id: person.id).coach_on).where.not(sent_by: "student")
                     .where("conversations.person_read_at IS NULL OR messages.created_at > conversations.person_read_at")
      scope = scope.where(conversation_id: conversation_ids) if conversation_ids
      scope.group(:conversation_id).count
    end

    # The number on the student app's Messages tab and Home.
    def self.total_for_person(person) = for_person(person).values.sum

    # The person in the chat has it open on their page: if there is something from the coach or
    # HiCoach they hadn't read, it is read now, and the coach's screen is told so that "Seen" shows.
    def self.read_by_person(conversation, now: Time.current)
      unread = conversation.messages.where.not(sent_by: "student")
      unread = unread.where("messages.created_at > ?", conversation.person_read_at) if conversation.person_read_at
      return unless unread.exists?

      conversation.update!(person_read_at: now)
      Live.read(conversation, by: "student")
    end
  end
end
