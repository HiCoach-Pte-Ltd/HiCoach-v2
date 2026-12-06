# One write at a time per coach: every service that changes a coach's lessons or series runs its
# changes inside CoachLock.with(coach). The lock is a PostgreSQL transaction-level advisory lock on
# the coach's id, so it is released when the transaction ends; other coaches are not held up.
module CoachLock
  # The lock key for a coach id (a uuid), as a 64-bit number.
  KEY_SQL = "hashtextextended($1::text, 0)".freeze

  def self.with(coach_profile)
    ActiveRecord::Base.transaction do
      ActiveRecord::Base.connection.exec_query("SELECT 1 FROM pg_advisory_xact_lock(#{KEY_SQL})", "CoachLock", [ coach_profile.id ])
      yield
    end
  end
end
