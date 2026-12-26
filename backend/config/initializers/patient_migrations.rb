# A database step that changes a table waits until nobody is in the middle of using it, and everybody who asks for that
# table afterwards waits behind the step. PostgreSQL sets no limit to that: one search left open for 12 seconds held up
# every page with a lesson for 10 (26 Dec 2026). So a step gives up after WAIT, which lets everybody through, and tries again.
# Still refused after TRIES, it stops the release: nothing of that step is kept, and the version before goes on
# (docs/deploy/releases.md, "Release at a quiet hour").
#
# A step outside a transaction (disable_ddl_transaction!) is left alone: half of it may be done, so it can't simply run again.
# For the same reason a step never does anything outside the database (a job, an email, a file, Airwallex): that would be done twice.
module PatientMigrations
  WAIT = "3s"
  PAUSE = 5 # seconds
  TRIES = 10

  private

  def ddl_transaction(migration)
    return super unless use_transaction?(migration)

    tries = 0
    begin
      super do
        connection.execute("SET LOCAL lock_timeout = '#{WAIT}'")
        yield
      end
    rescue ActiveRecord::LockWaitTimeout
      raise if (tries += 1) == TRIES

      sleep PAUSE
      retry
    end
  end
end
ActiveSupport.on_load(:active_record) { ActiveRecord::Migrator.prepend PatientMigrations }
