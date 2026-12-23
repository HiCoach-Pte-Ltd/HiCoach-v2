module Student
  module App
    # A person's chat with a coach as the app shows it: hicoach.app's chat page (Chat::StudentView), with its
    # words. The person writes, reports and blocks once their WhatsApp number is given
    # (Chat::StudentChat.writer?); until then write_line says so and web_url opens the chat on hicoach.app,
    # which asks for the number (the app's Account tab comes with piece A9).
    class ChatScreen
      attr_reader :view

      def initialize(coach, person, before: nil, now:)
        @coach = coach
        @person = person
        @now = now
        @view = Chat::StudentView.new(coach, person, before: before, now: now)
      end

      def call
        writer = Chat::StudentChat.writer?(@coach, @person)
        blocked = @view.blocked
        messages = @view.messages
        { coach: ChatList.coach(@coach), reply_line: Chat::ResponseTime.new(@coach, now: @now).line,
          conversation_id: @view.conversation&.id, messages: messages.map { message(_1) }, earlier: @view.earlier,
          empty_line: (@view.empty_line if messages.empty?), blocked: blocked, blocked_line: @view.blocked_line,
          # The menu's "Block" row: not for a coach who closed their account, where there is nobody to block.
          can_block: !@view.closed?,
          can_book: @view.can_book?,
          can_write: writer && blocked.nil?, write_line: (Copy.refusal("number_needed") unless writer),
          # hicoach.app shows it under the box to write in.
          whatsapp_url: (@view.whatsapp_url if writer && blocked.nil?),
          web_url: WebAddress.url("chat/#{@coach.slug}") }
      end

      private

      # A card's button opens the lesson link (code, for the app's own page) or hicoach.app (web_url).
      def message(row)
        card = row.card&.merge(code: (row.link_code if row.card[:url]), web_url: row.card[:url])
        { id: row.id, text: row.text, parts: row.parts, sent_by: row.sent_by, mine: row.mine, from: row.from,
          sent_at: row.sent_at.in_time_zone.iso8601, time: row.time, day: row.day, seen: row.seen, card: card }
      end
    end
  end
end
