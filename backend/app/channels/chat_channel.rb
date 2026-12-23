# One conversation, for the screens that have it open (spec, "Chat, 8 Dec 2026"). Subscribe with
# {"channel": "ChatChannel", "id": "<conversation id>"}. Only its coach and the person the coach
# chats with may listen. What arrives is a signal, not the message: see Chat::Live.
class ChatChannel < ApplicationCable::Channel
  periodically -> { connection.close_if_signed_out }, every: 1.minute

  def subscribed
    conversation = Conversation.find_by(id: params[:id])
    if conversation && Chat::Live.listener?(current_user, conversation)
      stream_for conversation
    else
      reject
    end
  end
end
