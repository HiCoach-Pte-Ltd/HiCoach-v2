# Every minute: requests still waiting at their answer deadline lapse (Requests::Lapse).
class LapseRequestsJob < ApplicationJob
  queue_as :default

  def perform
    Requests::Lapse.new(now: Time.current).call
  end
end
