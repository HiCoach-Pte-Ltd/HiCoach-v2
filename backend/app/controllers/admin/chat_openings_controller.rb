module Admin
  # The log of chats staff have opened: who, which chat, when (spec, "Admin panel sign-in").
  # chat_id narrows it to one chat.
  class ChatOpeningsController < BaseController
    LIST_SIZE = 200

    # GET /admin/chat_openings?chat_id=
    def index
      scope = ChatOpening.includes(:staff, conversation: [ :person, { coach_profile: :user } ])
      if params[:chat_id].present?
        @chat = Conversation.find(params[:chat_id])
        scope = scope.where(conversation: @chat)
      end
      @openings = scope.order(opened_at: :desc).limit(LIST_SIZE)
    end
  end
end
