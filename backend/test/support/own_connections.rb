# For tests that run two things at once, each on its own database connection, as they are for real.
# Such a test runs outside a transaction (use_transactional_tests = false) and clears up after itself,
# calling finish_threads first in its teardown.
module OwnConnections
  # The thread's value is :done, or the name of the database error that stopped it.
  def on_its_own_connection(&work)
    thread = Thread.new do
      Rails.application.executor.wrap(&work)
      :done
    rescue ActiveRecord::ActiveRecordError => e
      e.class.name
    end
    (@threads ||= []) << thread
    thread
  end

  # What a thread waits at until the test lets it go on.
  def gate = Queue.new.tap { (@gates ||= []) << _1 }

  # Holds a coach's lock, as a booking of theirs that is still going through does, until `go`.
  def hold_lock_of(coach, go)
    held = Queue.new
    thread = on_its_own_connection do
      CoachLock.with(coach) do
        held << true
        go.pop
      end
    end
    assert held.pop(timeout: 5), "the lock was never taken"
    thread
  end

  # Asked afresh each time: the same question twice is otherwise answered from the query cache.
  def wait_until(what)
    100.times do
      return if ActiveRecord::Base.uncached { yield }

      sleep 0.05
    end
    flunk "never happened: #{what}"
  end

  # How many connections to this database are waiting for a coach's lock.
  def waiting_for_a_coach
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted " \
      "AND database = (SELECT oid FROM pg_database WHERE datname = current_database())"
    )
  end

  # How many connections to this database are waiting for a row somebody else is changing. Such a lock names no database
  # itself, and other test workers have waits of their own.
  def waiting_for_a_row
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_locks WHERE NOT granted AND locktype IN ('transactionid', 'tuple') " \
      "AND pid IN (SELECT pid FROM pg_stat_activity WHERE datname = current_database())"
    )
  end

  # How many advisory locks are held or waited for in this database (other test workers have their own).
  def advisory_locks
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' " \
      "AND database = (SELECT oid FROM pg_database WHERE datname = current_database())"
    )
  end

  # Whatever happened, no thread is left holding a coach's lock for the tests that follow.
  # A thread that died of something else (a failing test's) doesn't stop the test clearing up.
  def finish_threads
    @gates&.each(&:close)
    @threads&.each do |thread|
      thread.join(15) || thread.kill
    rescue StandardError
      nil
    end
  end
end
