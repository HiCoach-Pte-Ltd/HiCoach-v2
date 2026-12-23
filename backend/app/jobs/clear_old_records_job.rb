# Every day: notices, chat text, and chat reports and blocks whose time in the data retention policy has passed are
# deleted (Retention; docs/data-retention.md), and accounts nobody has signed in to for 3 years are emailed,
# then closed (Identity::Inactive). What was deleted is written down (Disposal).
class ClearOldRecordsJob < ApplicationJob
  queue_as :default

  def perform
    cleared = Retention.clear_old!(now: Time.current)
    Disposal.record!(cleared.to_h, at: Time.current)
    done = Identity::Inactive.run(now: Time.current)
    Rails.logger.info("Retention: emailed #{done[:emailed]} inactive accounts and closed #{done[:closed]}")
  end
end
