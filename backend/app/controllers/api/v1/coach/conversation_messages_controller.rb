module Api
  module V1
    module Coach
      # The coach sends a message in one of their chats.
      class ConversationMessagesController < CoachController
        # POST /api/v1/coach/conversations/:conversation_id/messages {text}
        def create
          conversation = coach_profile.conversations.find_by(id: params[:conversation_id])
          return render_error(:not_found, "not_found", Copy.refusal("chat_not_found")) unless conversation

          now = Time.current
          message = ::Chat::Post.new(conversation, sender: current_user, as: "coach", text: params[:text], now: now).call
          render json: { message: ::Coach::ConversationView.message_json(message, now: now) }, status: :created
        rescue ::Requests::Refused => e
          render_error e.http_status, e.code, e.message
        end
      end
    end
  end
end
