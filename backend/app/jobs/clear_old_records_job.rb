# Every day: notices and chat text whose time in the data retention policy has passed are
# deleted (Retention; docs/data-retention.md).
class ClearOldRecordsJob < ApplicationJob
  queue_as :default

  def perform
    Retention.clear_old!(now: Time.current)
  end
end
