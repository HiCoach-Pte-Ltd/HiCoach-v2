module Api
  module V1
    module Coach
      # The coach sends a message or a card in one of their chats.
      class ConversationMessagesController < CoachController
        limit_sends only: %i[create lesson_card]
        before_action :find_conversation

        # POST /api/v1/coach/conversations/:conversation_id/messages {text}, or {card: "booking_page"}
        # for the card that opens the coach's booking page.
        def create
          now = Time.current
          card = params[:card].presence
          return render_error(:unprocessable_entity, "invalid_message", Copy.refusal("card_unknown")) unless [ nil, "booking_page" ].include?(card)

          text = card ? ::Chat::Cards.preview(card) : text_param(:text)
          sent(::Chat::Post.new(@conversation, sender: current_user, as: "coach", text: text, card: card, now: now).call, now)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        # POST /api/v1/coach/conversations/:conversation_id/lesson_card {the New lesson form}: a
        # lesson for the person in the chat, sent as a card.
        def lesson_card
          now = Time.current
          sent(::Chat::LessonCard.new(@conversation, params, sender: current_user, now: now).call, now)
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end

        private

        def find_conversation
          @conversation = coach_profile.conversations.find_by(id: params[:conversation_id])
          render_error(:not_found, "not_found", Copy.refusal("chat_not_found")) unless @conversation
        end

        def sent(message, now)
          render json: { message: ::Coach::ConversationView.message_json(message, @conversation, now: now) }, status: :created
        end
      end
    end
  end
end
