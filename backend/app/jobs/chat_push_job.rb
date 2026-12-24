# Sends one chat message to one phone of one person in the chat (Push.deliver_chat), queued by
# Push.send_for_chat once the message is saved, Push::CHAT_WAIT later. Its arguments are ids only, so no
# push token or message text sits in the job queue.
class ChatPushJob < ApplicationJob
  queue_as :default
  queue_with_priority AFTER_THE_OTHERS
  limits_concurrency(**PUSHES)

  # As PushJob: Firebase busy or failing is tried again, 4 tries in all, each one recorded.
  retry_on Push::Busy, wait: :polynomially_longer, attempts: 4 do |job, error|
    Rails.logger.warn("Push for chat message #{job.arguments.first} given up after 4 tries: #{error.message}")
    Push.given_up(error)
  end

  def perform(message_id, reader_id, device_id)
    message = Message.find_by(id: message_id) or return
    reader = User.find_by(id: reader_id) or return
    device = PushDevice.find_by(id: device_id) or return
    return if Push::Night.put_off?(self) { |soon, morning|
      Push::Night.meet?(message.conversation, soon) || Push::Night.expired_by?(Push::ChatWords.for(message, reader), morning)
    }

    Push.deliver_chat(message, reader, device)
  end
end
