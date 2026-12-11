# The locks behind Import::V1::Quiet: while the v1 import runs, each of these stops it instead of
# reaching a person or a payment company. Outside the import they do nothing.
require "net/http"

# A job is refused when it is handed over, not when it reaches the queue: a job that waits for the
# commit (enqueue_after_transaction_commit) reaches its before_enqueue callbacks and the queue adapter
# only after the import's transaction has committed, which is too late.
ActiveSupport.on_load(:active_job) do
  prepend(Module.new do
    def enqueue(...)
      Import::V1::Quiet.refuse!("queue a job")
      super
    end
  end)

  # Several jobs at once don't go through enqueue. Rails wraps perform_all_later to wait for the commit
  # when Active Record loads; this is added after that, in the same order of hooks, so it is outermost.
  ActiveSupport.on_load(:active_record) do
    ActiveJob.singleton_class.prepend(Module.new do
      def perform_all_later(...)
        Import::V1::Quiet.refuse!("queue jobs")
        super
      end
    end)
  end
end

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
