# The answer deadline timer (Requests::Lapse) looks up waiting requests every minute: partial indexes
# keep those look-ups to the few rows still waiting.
class AddWaitingRequestIndexes < ActiveRecord::Migration[8.1]
  def change
    add_index :reschedule_requests, :new_starts_at, where: "status = 'waiting'",
                                                    name: "index_reschedule_requests_waiting_on_new_starts_at"
    add_index :recurring_series, :starts_on, where: "status = 'waiting_for_coach'",
                                             name: "index_recurring_series_waiting_on_starts_on"
  end
end
