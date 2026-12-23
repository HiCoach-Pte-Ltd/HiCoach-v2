# One line of the security log for each kind of data a daily clean-up looked at: which kind, when, and how many it
# deleted, 0 when nothing was due (docs/data-retention.md, "How it is carried out", approved by Joshua, 11 Dec 2026).
# It shows an auditor that old data is really deleted. It says nothing of whose data it was, and is kept for 1 year.
class Disposal < ApplicationRecord
  # counts: { kind => how many }.
  def self.record!(counts, at:)
    where(created_at: ...at - Retention::SECURITY_LOG_FOR).delete_all
    insert_all!(counts.map { |kind, deleted| { kind: kind, deleted: deleted, created_at: at } })
  end
end
