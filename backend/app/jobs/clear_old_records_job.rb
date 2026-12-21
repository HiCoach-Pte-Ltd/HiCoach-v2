# Every day: notices, chat text and chat reports whose time in the data retention policy has passed are
# deleted (Retention; docs/data-retention.md).
class ClearOldRecordsJob < ApplicationJob
  queue_as :default

  def perform
    Retention.clear_old!(now: Time.current)
  end
end
