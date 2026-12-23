module Admin
  # A message from HiCoach into a chat (spec, "HiCoach staff in a chat"): both sides see it labelled
  # "HiCoach"; the server keeps which staff member wrote it. It isn't the coach's reply, so the chat
  # stays on the "not answering" list (Chat::Post). Staff can write in a blocked chat.
  class ChatMessagesController < BaseController
    # POST /admin/chats/:chat_id/messages {text, press}
    def create
      chat = Conversation.find(params[:chat_id])
      ::Chat::Post.new(chat, sender: current_staff, as: "staff", text: text_param(:text), id: text_param(:press)).call
      redirect_to admin_chat_path(chat, anchor: "latest"), notice: "Sent as HiCoach."
    rescue ::Requests::Refused => e
      redirect_to admin_chat_path(chat, anchor: "latest"), alert: e.message
    end
  end
end
