# The locks behind Import::V1::Quiet: while the v1 import runs, each of these stops it instead of
# reaching a person or a payment company. Outside the import they do nothing.
require "net/http"

ActiveSupport.on_load(:active_job) do
  before_enqueue { Import::V1::Quiet.refuse!("queue a job") }
end

# Queueing several jobs at once runs no before_enqueue.
ActiveJob.singleton_class.prepend(Module.new do
  def perform_all_later(...)
    Import::V1::Quiet.refuse!("queue jobs")
    super
  end
end)

ActiveSupport.on_load(:action_mailer) do
  register_interceptor(Class.new { def self.delivering_email(_message) = Import::V1::Quiet.refuse!("send an email") })
end

# Every outside service v2 talks to is called with Net::HTTP: Airwallex, Google, the weather sources.
# start is refused too, so not even a connection is opened.
Net::HTTP.prepend(Module.new do
  def start(...)
    Import::V1::Quiet.refuse!("make a web request")
    super
  end

  def request(...)
    Import::V1::Quiet.refuse!("make a web request")
    super
  end
end)

ActionCable::Server::Base.prepend(Module.new do
  def broadcast(...)
    Import::V1::Quiet.refuse!("send a live message to an open app")
    super
  end
end)
