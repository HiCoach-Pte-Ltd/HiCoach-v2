module Chat
  # The coach sends a lesson into a chat (spec, "Chat, 8 Dec 2026": "New lesson" from a chat, the
  # usual form, lands as a card with a "Confirm" button for the student). It is a lesson link
  # (LessonLinks::Create) for the person in the chat and nobody else: the student picked on the form
  # must be one they book for, and a link for someone new is theirs to confirm from the start.
  # Refused as a lesson link is refused, and as a message is: in a blocked chat, and to a person
  # whose account is switched off (before any lesson is made).
  class LessonCard
    def initialize(conversation, params, sender:, now: Time.current)
      @conversation = conversation
      @params = params
      @sender = sender
      @now = now
    end

    # The card's message.
    def call
      coach = @conversation.coach_profile
      person = @conversation.person
      Conversation.transaction do
        Blocks.check!(@conversation.reload, "coach")
        Identity::Access.check_chat!(@conversation, "coach")
        link = LessonLinks::Create.new(coach, @params, now: @now, tell: false).call   # the message tells them
        lesson = link.first_lesson
        if lesson.payer_id.nil?
          link.update!(claimed_by: person, claimed_at: @now)
        elsif lesson.payer_id != person.id
          raise Requests::Refused.new("link_student", Copy.refusal("card_student"))
        end
        Post.new(@conversation, sender: @sender, as: "coach", text: Cards.preview("lesson", link: link, now: @now),
                                card: "lesson", lesson_link: link, now: @now).call
      end
    end
  end
end
