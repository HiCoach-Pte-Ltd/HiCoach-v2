module Chat
  # Block (spec, "Chat, 8 Dec 2026"): either side can block the other in their chat. While a block
  # is on, neither of the two can send there; HiCoach staff still can. Lessons already booked, and
  # lesson links already sent, carry on as before.
  module Blocks
    COLUMN = { "coach" => :blocked_by_coach_at, "student" => :blocked_by_person_at }.freeze

    # Raises chat_blocked (409) if side, "coach" or "student", can't send in the conversation.
    def self.check!(conversation, side)
      blocked = conversation.blocked_for(side)
      return unless blocked

      raise Requests::Refused.new("chat_blocked", message(conversation, side, blocked))
    end

    def self.block(conversation, side, now: Time.current)
      conversation.update!(COLUMN.fetch(side) => now) unless conversation[COLUMN.fetch(side)]
      Live.blocked(conversation, by: side)
    end

    def self.unblock(conversation, side)
      conversation.update!(COLUMN.fetch(side) => nil)
      Live.blocked(conversation, by: side)
    end

    def self.message(conversation, side, blocked)
      return "You can't send messages in this chat." unless blocked == "by_you"

      other = side == "coach" ? conversation.person.name : conversation.coach_profile.user.name
      "You blocked #{Copy.first_name(other)}. Unblock to send a message."
    end
    private_class_method :message
  end
end
