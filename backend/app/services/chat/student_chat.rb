module Chat
  # The rules of a person's chat with a coach that hicoach.app's chat page (Web::ChatsController) and the
  # app's (Api::V1::Student::ChatsController) both follow, so the two can't differ (spec, "Chat, 8 Dec
  # 2026"). The chat is found by the coach's booking page address, because it doesn't exist until the
  # first message.
  module StudentChat
    # The coach at a booking page address, or at one they used before. nil for an address that is
    # nobody's, and for a coach whose account is switched off, as on their booking page.
    #
    # A coach who closed their own account is found only by reader, someone who has a chat with them:
    # it stays to be read (Joshua, 21 Dec 2026), and nobody can write in it (StudentView#blocked,
    # Identity::Access.check_chat!). To everyone else that coach doesn't exist either.
    def self.coach(slug, reader: nil)
      slug = slug.to_s
      coach = CoachProfile.find_by(slug: slug) || CoachProfileOldSlug.find_by(slug: slug)&.coach_profile
      return unless coach

      coach if open?(coach, reader)
    end

    # Whether this person can open a chat with the coach. A page shows "Message Daniel" only while they can.
    def self.open?(coach, person)
      return true if Identity::Access.bookable?(coach)

      person.present? && Identity::Access.chat_kept?(coach) && coach.conversations.where(person: person).where.not(last_message_at: nil).exists?
    end

    # The chat's address for a page's Message button, or nil when they can't open it.
    def self.path(coach, person) = ("/chat/#{coach.slug}" if open?(coach, person))

    # Signed in, and not the coach themself (a coach answers in the coach app).
    def self.person?(coach, user) = user.present? && user.id != coach.user_id

    # They can write, report and block once their WhatsApp number is given (it is part of signing up).
    def self.writer?(coach, user) = person?(coach, user) && user.whatsapp_number.present?

    # The person's message. Their first one makes the chat, so a coach's list never holds an empty one.
    # Refused as Chat::Post refuses; nothing is made then. id: Chat::Post's.
    def self.send!(coach, person, text, now: Time.current, id: nil)
      ApplicationRecord.transaction do
        conversation = coach.conversations.find_by(person: person) || coach.conversations.create_or_find_by!(person: person)
        Post.new(conversation, sender: person, as: "student", text: text, now: now, id: id).call
      end
    end
  end
end
