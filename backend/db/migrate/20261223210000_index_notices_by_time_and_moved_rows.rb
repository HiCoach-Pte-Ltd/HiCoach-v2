# LapseRequestsJob looks every minute for urgent emails that were never sent (Emails::Missed), and CardHoldsJob asks
# every 5 minutes who came from the old app (User#moved_from_v1?). Both read the whole table without these.
# Made without locking the tables: concurrently, so outside a transaction.
class IndexNoticesByTimeAndMovedRows < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :notifications, :created_at, algorithm: :concurrently
    add_index :v1_imports, [ :v2_table, :v2_id ], algorithm: :concurrently
  end
end
