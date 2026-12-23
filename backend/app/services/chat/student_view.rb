module Chat
  # The student's side of their chat with a coach, as the page at hicoach.app/chat/daniel-reyes
  # draws it (spec, "Chat, 8 Dec 2026"): who the coach is and how fast they usually reply, then a
  # page of 30 messages, the oldest first. person is the one signed in: the student, or the parent
  # who books for a child. There is no chat until they send their first message, so `conversation`
  # may be nil; a coach can also have started it.
  class StudentView
    PER_PAGE = 30
    # The button at the top of the chat that opens Report and Block, as in the app.
    MENU_LABEL = "Report or block".freeze

    # One message as the page shows it. `from` is "HiCoach" on a staff message; `card` is nil for
    # plain text (Chat::Cards); `parts` are its words and links (Chat::Links.json); `link_code` is a lesson card's link code.
    Row = Struct.new(:id, :text, :parts, :sent_by, :mine, :from, :sent_at, :time, :day, :seen, :card, :link_code, keyword_init: true)

    attr_reader :conversation

    def initialize(coach_profile, person, before: nil, now: Time.current)
      @coach = coach_profile
      @person = person
      @before = before
      @now = now
      @conversation = coach_profile.conversations.find_by(person: person)
    end

    def coach_name = @coach.user.name
    def coach_first_name = Copy.first_name(coach_name)
    def coach_photo_url = @coach.photo_link

    # The coach closed their own account: the chat stays to be read and nobody can write in it
    # (Joshua, 21 Dec 2026).
    def closed? = Identity::Access.closed?(@coach.user)

    # Whether the top of the chat has "Book", which opens the coach's booking page: for as long as they are on
    # HiCoach (spec, "Booking from chat").
    def can_book? = !closed?

    # "by_you" (the person blocked the coach, and can unblock), "by_them", or nil. A closed coach's
    # chat reads as "by_them" on every screen: a line in place of the box to write in, and nothing
    # to unblock.
    def blocked = closed? ? "by_them" : @conversation&.blocked_for("student")

    # What shows in place of the box to write in while nobody can write; nil when the person can.
    def blocked_line
      return "#{coach_first_name} is no longer on HiCoach. You can still read this chat, but no new messages can be sent." if closed?

      case blocked
      when "by_you" then "You blocked #{coach_first_name}. Neither of you can send messages here."
      when "by_them" then "You can't send messages in this chat."
      end
    end

    # Nothing to ask for in a chat nobody can write in.
    def empty_line
      return "No messages yet." if blocked

      "No messages yet. Ask #{coach_first_name} a question, or message about a lesson."
    end

    # Who wrote a message, for a screen reader: the bubbles' side and colour say it to the eye.
    def said_by(row) = row.mine ? "You" : (row.from || coach_first_name)

    # The label of the box to write in.
    def write_label = "Message #{coach_first_name}"

    # The coach's WhatsApp chat, for photos and videos. A coach's number is only for someone with a
    # lesson, a lesson link or a chat with them.
    def whatsapp_url
      number = @coach.user.whatsapp_number
      return nil if number.blank?
      return nil unless @conversation || People.new(@coach).booked?(@person)

      WhatsappNumber.chat_url(number)
    end

    # The page of messages: the latest, or the ones before `before`.
    def messages
      @messages ||= begin
        seen = seen_message_id
        shown.map do |m|
          Row.new(id: m.id, text: m.body, parts: Links.json(m), sent_by: m.sent_by, mine: m.sent_by == "student",
                  from: (Message::STAFF_NAME if m.sent_by == "staff"), sent_at: m.created_at,
                  time: Copy.time(m.created_at), day: Labels.day(m.created_at, @now), seen: m.id == seen,
                  card: Cards.json(m, @conversation, viewer: "student", now: @now),
                  link_code: (m.lesson_link&.display_code if m.card == "lesson"))
        end
      end
    end

    # The id to ask for the page before this one with, or nil at the start of the chat.
    def earlier
      shown.first.id if found.size > PER_PAGE
    end

    # True while this is a page of earlier messages, not the latest.
    def earlier_page? = anchor.present?

    private

    def shown = @shown ||= found.first(PER_PAGE).reverse

    # One message more than a page, to know whether there are earlier ones.
    def found
      @found ||= if @conversation
        page.includes(lesson_link: %i[lesson recurring_series]).order(created_at: :desc, id: :desc).limit(PER_PAGE + 1).to_a
      else
        []
      end
    end

    def page
      return @conversation.messages unless anchor

      @conversation.messages.where("(messages.created_at, messages.id) < (?, ?)", anchor.created_at, anchor.id)
    end

    # The message `before` names, when it is one of this chat's.
    def anchor
      return @anchor if defined?(@anchor)

      @anchor = (@conversation.messages.find_by(id: @before) if @conversation && uuid?(@before))
    end

    def uuid?(value) = value.to_s.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)

    # The person's last message, if the coach has read it.
    def seen_message_id
      read_at = @conversation&.coach_read_at
      return nil unless read_at

      last_id, sent_at = @conversation.messages.where(sent_by: "student").order(created_at: :desc, id: :desc).pick(:id, :created_at)
      last_id if sent_at && sent_at <= read_at
    end
  end
end
